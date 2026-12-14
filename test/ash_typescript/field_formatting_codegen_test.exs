# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.FieldFormattingCodegenTest do
  # async: false — the "TypeScript codegen config option formatting" describe
  # still mutates Application env for the RPC hook keys
  # (TestHelpers.rpc_hook_config_keys/0).
  use ExUnit.Case, async: false

  alias AshTypescript.Test.Formatters
  alias AshTypescript.Test.TestHelpers

  # Output formatter variants use AshTypescript.Manifest.redecorate/2 so typed
  # controller route names and types follow the formatter too.
  setup_all do
    base = AshTypescript.manifest()

    %{
      manifests: %{
        camel: base,
        pascal_out: AshTypescript.Manifest.redecorate(base, output_formatter: :pascal_case),
        snake_out: AshTypescript.Manifest.redecorate(base, output_formatter: :snake_case),
        custom_out:
          AshTypescript.Manifest.redecorate(base, output_formatter: {Formatters, :custom_format}),
        custom_suffix_out:
          AshTypescript.Manifest.redecorate(base,
            output_formatter: {Formatters, :custom_format_with_suffix, ["gen"]}
          )
      }
    }
  end

  describe "TypeScript codegen field formatting - built-in formatters" do
    test "generates camelCase field names with :camel_case formatter", %{manifests: manifests} do
      {:ok, typescript_output} =
        AshTypescript.Test.CodegenTestHelper.generate_all_content(:ash_typescript,
          manifest: manifests.camel
        )

      assert String.contains?(typescript_output, "name: string")
      assert String.contains?(typescript_output, "email: string")
      assert String.contains?(typescript_output, "active: boolean | null")
      assert String.contains?(typescript_output, "isSuperAdmin: boolean | null")
      assert String.contains?(typescript_output, "title: string")
      assert String.contains?(typescript_output, "completed: boolean | null")

      assert String.contains?(typescript_output, "fields: readonly UnifiedFieldSelection")

      refute String.contains?(typescript_output, "user_name: string")
      refute String.contains?(typescript_output, "user_email: string | null")
      refute String.contains?(typescript_output, "created_at: UtcDateTime")
    end

    test "generates PascalCase field names with :pascal_case formatter", %{manifests: manifests} do
      {:ok, typescript_output} =
        AshTypescript.Test.CodegenTestHelper.generate_all_content(:ash_typescript,
          manifest: manifests.pascal_out
        )

      assert String.contains?(typescript_output, "Name: string")
      assert String.contains?(typescript_output, "Email: string")
      assert String.contains?(typescript_output, "Active: boolean | null")
      assert String.contains?(typescript_output, "IsSuperAdmin: boolean | null")
      assert String.contains?(typescript_output, "Title: string")
      assert String.contains?(typescript_output, "Completed: boolean | null")

      refute String.contains?(typescript_output, "user_name: string")
      refute String.contains?(typescript_output, "is_super_admin: boolean | null")
    end

    test "generates snake_case field names with :snake_case formatter", %{manifests: manifests} do
      {:ok, typescript_output} =
        AshTypescript.Test.CodegenTestHelper.generate_all_content(:ash_typescript,
          manifest: manifests.snake_out
        )

      assert String.contains?(typescript_output, "name: string")
      assert String.contains?(typescript_output, "email: string")
      assert String.contains?(typescript_output, "active: boolean | null")
      assert String.contains?(typescript_output, "is_super_admin: boolean | null")
      assert String.contains?(typescript_output, "title: string")
      assert String.contains?(typescript_output, "completed: boolean | null")

      refute String.contains?(typescript_output, "isSuperAdmin: boolean | null")
      refute String.contains?(typescript_output, "userName: string")
    end
  end

  describe "TypeScript codegen field formatting - custom formatters" do
    test "generates field names with custom formatters", %{manifests: manifests} do
      {:ok, typescript_output} =
        AshTypescript.Test.CodegenTestHelper.generate_all_content(:ash_typescript,
          manifest: manifests.custom_out
        )

      assert String.contains?(typescript_output, "custom_name: string")
      assert String.contains?(typescript_output, "custom_email: string")
      assert String.contains?(typescript_output, "custom_active: boolean | null")
      assert String.contains?(typescript_output, "custom_title: string")
      assert String.contains?(typescript_output, "custom_completed: boolean | null")

      custom_name_count =
        (typescript_output |> String.split("custom_name: string") |> length()) - 1

      custom_email_count =
        (typescript_output |> String.split("custom_email: string") |> length()) - 1

      custom_title_count =
        (typescript_output |> String.split("custom_title: string") |> length()) - 1

      assert custom_name_count > 0
      assert custom_email_count > 0
      assert custom_title_count > 0
    end

    test "generates field names with custom formatters with arguments", %{manifests: manifests} do
      {:ok, typescript_output} =
        AshTypescript.Test.CodegenTestHelper.generate_all_content(:ash_typescript,
          manifest: manifests.custom_suffix_out
        )

      assert String.contains?(typescript_output, "name_gen: string")
      assert String.contains?(typescript_output, "email_gen: string")
      assert String.contains?(typescript_output, "title_gen: string")

      # A field `name` would be left unformatted (not a parameter, like
      # `pathSegment(name: string, …)`).
      refute typescript_output =~ ~r/(^|[{;,])\s*name: string/m
      refute String.contains?(typescript_output, "email: string")
      refute String.contains?(typescript_output, "title: string")
    end
  end

  describe "TypeScript codegen config option formatting" do
    # The hook context fields are only emitted when the corresponding hooks are
    # configured, so set them explicitly rather than relying on ambient config.
    setup do
      TestHelpers.restore_application_env_on_exit(TestHelpers.rpc_hook_config_keys())

      Application.put_env(
        :ash_typescript,
        :rpc_action_before_request_hook,
        "RpcHooks.beforeActionRequest"
      )

      Application.put_env(
        :ash_typescript,
        :rpc_validation_before_request_hook,
        "RpcHooks.beforeValidationRequest"
      )

      Application.put_env(
        :ash_typescript,
        :rpc_action_before_channel_push_hook,
        "ChannelHooks.beforeChannelPush"
      )

      Application.put_env(
        :ash_typescript,
        :rpc_validation_before_channel_push_hook,
        "ChannelHooks.beforeValidationChannelPush"
      )

      :ok
    end

    # Regression test for #91: the HTTP renderer and hook context config fields
    # hardcoded camelCase, so with a non-camelCase formatter the generated config
    # *types* declared `fetchOptions`/`customFetch`/`hookCtx` while the static
    # fetch helpers read `fetch_options`/`custom_fetch`/`hook_ctx` off the same
    # config object - making both options impossible to pass.
    test "formats RPC config option names with :snake_case formatter", %{manifests: manifests} do
      {:ok, typescript_output} =
        AshTypescript.Test.CodegenTestHelper.generate_all_content(:ash_typescript,
          manifest: manifests.snake_out
        )

      assert String.contains?(typescript_output, "fetch_options?: RequestInit;")
      assert String.contains?(typescript_output, "custom_fetch?: (input: RequestInfo")
      assert String.contains?(typescript_output, "headers?: Record<string, string>;")

      # The per-action config types are built by ConfigBuilder and emit the hook
      # field without a `| undefined` union, which distinguishes them from the
      # shared config types in TypescriptStatic - so these pin ConfigBuilder
      # specifically rather than passing on TypescriptStatic's output alone.
      assert String.contains?(typescript_output, "hook_ctx?: ActionHookContext;")
      assert String.contains?(typescript_output, "hook_ctx?: ValidationHookContext;")
      assert String.contains?(typescript_output, "hook_ctx?: ActionChannelHookContext;")
      assert String.contains?(typescript_output, "hook_ctx?: ValidationChannelHookContext;")

      # The channel push helpers read the handlers from the config the
      # beforeChannelPush hook returns, under the formatted names.
      assert String.contains?(typescript_output, "processedConfig.result_handler(result);")
      assert String.contains?(typescript_output, "(processedConfig.error_handler\n")
      assert String.contains?(typescript_output, "(processedConfig.timeout_handler\n")

      refute String.contains?(typescript_output, "fetchOptions?:")
      refute String.contains?(typescript_output, "customFetch?:")
      refute String.contains?(typescript_output, "hookCtx?:")
    end

    test "formats RPC config option names with a custom formatter", %{manifests: manifests} do
      {:ok, typescript_output} =
        AshTypescript.Test.CodegenTestHelper.generate_all_content(:ash_typescript,
          manifest: manifests.custom_out
        )

      assert String.contains?(typescript_output, "custom_fetch_options?: RequestInit;")
      assert String.contains?(typescript_output, "custom_custom_fetch?: (input: RequestInfo")
      assert String.contains?(typescript_output, "custom_headers?: Record<string, string>;")

      assert String.contains?(typescript_output, "custom_hook_ctx?: ActionHookContext;")
      assert String.contains?(typescript_output, "custom_hook_ctx?: ValidationHookContext;")

      refute String.contains?(typescript_output, "fetchOptions?:")
      refute String.contains?(typescript_output, "customFetch?:")
      refute String.contains?(typescript_output, "hookCtx?:")
    end
  end
end
