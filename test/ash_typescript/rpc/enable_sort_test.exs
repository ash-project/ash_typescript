# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.EnableSortTest do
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

  describe "enable_sort? option - TypeScript codegen" do
    setup do
      {:ok, ts_output} = AshTypescript.Test.CodegenTestHelper.generate_all_content()
      {:ok, ts_output: ts_output}
    end

    test "action with enable_sort?: false does not have sort field but has filter field", %{
      ts_output: ts_output
    } do
      config_match =
        Regex.named_captures(
          ~r/export type ListTodosNoSortConfig[^{]*\{(?<body>[^}]+)\}/,
          ts_output
        )

      assert config_match != nil, "ListTodosNoSortConfig should exist"
      config_body = config_match["body"]

      refute config_body =~ "sort?:", "Config should not have sort field"
      assert config_body =~ "filter?:", "Config should have filter field"
      assert config_body =~ "fields:", "Config should have fields field"
    end

    test "action with both enable_filter?: false and enable_sort?: false has neither", %{
      ts_output: ts_output
    } do
      config_match =
        Regex.named_captures(
          ~r/export type ListTodosNoFilterNoSortConfig[^{]*\{(?<body>[^}]+)\}/,
          ts_output
        )

      assert config_match != nil, "ListTodosNoFilterNoSortConfig should exist"
      config_body = config_match["body"]

      refute config_body =~ "filter?:", "Config should not have filter field"
      refute config_body =~ "sort?:", "Config should not have sort field"
      assert config_body =~ "fields:", "Config should have fields field"
    end
  end

  describe "enable_sort? - disabled options are never in the exported config" do
    # The function takes `Config extends <Name>Config`, which skips TypeScript's
    # excess-property check, so a missing key alone doesn't reject it.
    setup do
      {:ok, ts_output} = AshTypescript.Test.CodegenTestHelper.generate_all_content()
      {:ok, ts_output: ts_output}
    end

    defp config_type(ts_output, name) do
      [body] = Regex.run(~r/^export type #{name} = \{\n.*?^\};$/ms, ts_output)
      body
    end

    test "enable_sort?: false types sort as never", %{ts_output: ts_output} do
      config = config_type(ts_output, "ListTodosNoSortConfig")

      assert config =~ "\n  sort?: never;\n"
      refute config =~ "SortString"
      refute config =~ "filter?: never"
    end

    test "both disabled types filter and sort as never", %{ts_output: ts_output} do
      config = config_type(ts_output, "ListTodosNoFilterNoSortConfig")

      assert config =~ "\n  filter?: never;\n"
      assert config =~ "\n  sort?: never;\n"
    end

    test "with both enabled neither is never", %{ts_output: ts_output} do
      config = config_type(ts_output, "ListTodosConfig")

      refute config =~ "filter?: never"
      refute config =~ "sort?: never"
      assert config =~ "  filter?: TodoFilterInput;\n"
      assert config =~ "  sort?: SortString<TodoSortField> | SortString<TodoSortField>[];\n"
    end
  end

  describe "enable_sort? - TypeScript function body generation" do
    setup do
      {:ok, ts_output} = AshTypescript.Test.CodegenTestHelper.generate_all_content()
      {:ok, ts_output: ts_output}
    end

    test "function with enable_sort?: false doesn't include sort in payload", %{
      ts_output: ts_output
    } do
      function_match =
        Regex.named_captures(
          ~r/export async function listTodosNoSort[^{]*\{(?<body>[\s\S]*?)\n\}/,
          ts_output
        )

      assert function_match != nil, "listTodosNoSort function should exist"
      function_body = function_match["body"]

      refute function_body =~ "config.sort", "Function body should not reference config.sort"
      assert function_body =~ "config.filter", "Function body should reference config.filter"
    end

    test "function with both disabled doesn't include filter or sort in payload", %{
      ts_output: ts_output
    } do
      function_match =
        Regex.named_captures(
          ~r/export async function listTodosNoFilterNoSort[^{]*\{(?<body>[\s\S]*?)\n\}/,
          ts_output
        )

      assert function_match != nil, "listTodosNoFilterNoSort function should exist"
      function_body = function_match["body"]

      refute function_body =~ "config.filter",
             "Function body should not reference config.filter"

      refute function_body =~ "config.sort", "Function body should not reference config.sort"
      assert function_body =~ "config.page", "Function body should reference config.page"
    end

    test "channel function with enable_sort?: false takes and sends no sort", %{
      ts_output: ts_output
    } do
      function = channel_function(ts_output, "listTodosNoSortChannel")

      refute function =~ "sort?:"
      refute function =~ "config.sort"
      assert function =~ "filter?:"
      assert function =~ "config.filter"
    end

    test "action with enable_sort?: false still has pagination in config", %{
      ts_output: ts_output
    } do
      config_match =
        Regex.named_captures(
          ~r/export type ListTodosNoSortConfig[^{]*\{(?<body>[^}]+)\}/,
          ts_output
        )

      assert config_match != nil, "ListTodosNoSortConfig should exist"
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
