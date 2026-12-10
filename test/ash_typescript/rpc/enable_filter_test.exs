# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.EnableFilterTest do
  use ExUnit.Case

  @moduletag :ash_typescript

  # Snapshot the global config this module mutates so it cannot leak into
  # later test modules.
  setup_all do
    AshTypescript.Test.TestHelpers.restore_application_env_on_exit([:enable_namespace_files])
  end

  setup do
    Application.put_env(:ash_typescript, :enable_namespace_files, false)
    :ok
  end

  describe "enable_filter? option - TypeScript codegen" do
    setup do
      {:ok, ts_output} = AshTypescript.Test.CodegenTestHelper.generate_all_content()
      {:ok, ts_output: ts_output}
    end

    test "action with enable_filter?: false does not have filter field but has sort field", %{
      ts_output: ts_output
    } do
      config_match =
        Regex.named_captures(
          ~r/export type ListTodosNoFilterConfig[^{]*\{(?<body>[^}]+)\}/,
          ts_output
        )

      assert config_match != nil, "ListTodosNoFilterConfig should exist"
      config_body = config_match["body"]

      refute config_body =~ "filter?:", "Config should not have filter field"
      assert config_body =~ "sort?:", "Config should have sort field"
      assert config_body =~ "fields:", "Config should have fields field"
    end

    test "action with enable_filter?: true (default) has filter field in config", %{
      ts_output: ts_output
    } do
      config_match =
        Regex.named_captures(
          ~r/export type ListTodosConfig[^{]*\{(?<body>[^}]+)\}/,
          ts_output
        )

      assert config_match != nil, "ListTodosConfig should exist"
      config_body = config_match["body"]

      assert config_body =~ "filter?:", "Config should have filter field"
      assert config_body =~ "sort?:", "Config should have sort field"
    end
  end

  describe "enable_filter? - a disabled filter is never in the exported config" do
    # The function takes `Config extends <Name>Config`, which skips TypeScript's
    # excess-property check, so a missing key alone doesn't reject it.
    test "enable_filter?: false types filter as never" do
      {:ok, ts_output} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      [config] =
        Regex.run(~r/^export type ListTodosNoFilterConfig = \{\n.*?^\};$/ms, ts_output)

      assert config =~ "\n  filter?: never;\n"
      refute config =~ "TodoFilterInput"
      refute config =~ "sort?: never"
    end
  end

  describe "enable_filter? - TypeScript function body generation" do
    setup do
      {:ok, ts_output} = AshTypescript.Test.CodegenTestHelper.generate_all_content()
      {:ok, ts_output: ts_output}
    end

    test "function with enable_filter?: false doesn't include filter in payload", %{
      ts_output: ts_output
    } do
      function_match =
        Regex.named_captures(
          ~r/export async function listTodosNoFilter[^{]*\{(?<body>[\s\S]*?)\n\}/,
          ts_output
        )

      assert function_match != nil, "listTodosNoFilter function should exist"
      function_body = function_match["body"]

      refute function_body =~ "config.filter", "Function body should not reference config.filter"
      assert function_body =~ "config.sort", "Function body should reference config.sort"
    end

    test "channel function with enable_filter?: false takes and sends no filter", %{
      ts_output: ts_output
    } do
      function = channel_function(ts_output, "listTodosNoFilterChannel")

      refute function =~ "filter?:"
      refute function =~ "config.filter"
      assert function =~ "sort?:"
      assert function =~ "config.sort"
    end

    test "channel function with filter and sort enabled (default) takes and sends both", %{
      ts_output: ts_output
    } do
      function = channel_function(ts_output, "listTodosChannel")

      assert function =~ "filter?: TodoFilterInput;"
      assert function =~ "...(config.filter && { filter: config.filter })"
      assert function =~ "sort?:"
      assert function =~ "config.sort"
    end

    test "action with enable_filter?: false still has pagination in config", %{
      ts_output: ts_output
    } do
      config_match =
        Regex.named_captures(
          ~r/export type ListTodosNoFilterConfig[^{]*\{(?<body>[^}]+)\}/,
          ts_output
        )

      assert config_match != nil, "ListTodosNoFilterConfig should exist"
      config_body = config_match["body"]

      assert config_body =~ "page?:", "Config should have page field for pagination"
    end
  end

  # The whole channel function: its inline config type and its payload.
  defp channel_function(ts_output, name) do
    [_, rest] = String.split(ts_output, "export async function #{name}<", parts: 2)
    rest |> String.split("\n}\n", parts: 2) |> hd()
  end
end
