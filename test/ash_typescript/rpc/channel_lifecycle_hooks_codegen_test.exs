# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.ChannelLifecycleHooksCodegenTest do
  use ExUnit.Case

  alias AshTypescript.Test.TestHelpers

  @moduletag :ash_typescript

  setup do
    Application.put_env(:ash_typescript, :enable_namespace_files, false)

    TestHelpers.restore_application_env_on_exit(TestHelpers.rpc_hook_config_keys())
  end

  describe "TypeScript generation with channel action hooks enabled" do
    test "exports ActionChannelHookContext type alias when action channel hooks configured" do
      Application.put_env(
        :ash_typescript,
        :rpc_action_before_channel_push_hook,
        "ChannelHooks.beforePush"
      )

      Application.put_env(
        :ash_typescript,
        :rpc_action_channel_hook_context_type,
        "ChannelHooks.ActionContext"
      )

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ "export type ActionChannelHookContext = ChannelHooks.ActionContext;"
    end

    test "includes hookCtx in channel action config when channel hooks enabled" do
      Application.put_env(
        :ash_typescript,
        :rpc_action_before_channel_push_hook,
        "ChannelHooks.beforePush"
      )

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ ~r/hookCtx\?: ActionChannelHookContext;/
    end

    test "includes beforeChannelPush hook call in channel action function" do
      Application.put_env(
        :ash_typescript,
        :rpc_action_before_channel_push_hook,
        "ChannelHooks.beforeChannelPush"
      )

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ "executeActionChannelPush"
      assert typescript =~ "let processedConfig = config;"
      assert typescript =~ "if (ChannelHooks.beforeChannelPush)"

      assert typescript =~
               ~r/processedConfig = await ChannelHooks\.beforeChannelPush\(payload\["action"\], config\);/
    end

    test "includes afterChannelResponse hook call for ok response" do
      Application.put_env(
        :ash_typescript,
        :rpc_action_after_channel_response_hook,
        "ChannelHooks.afterChannelResponse"
      )

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ "executeActionChannelPush"
      assert typescript =~ "if (ChannelHooks.afterChannelResponse)"

      assert typescript =~
               ~r/await ChannelHooks\.afterChannelResponse\(payload\["action"\], "ok", result, processedConfig\);/
    end

    test "includes afterChannelResponse hook call for error response" do
      Application.put_env(
        :ash_typescript,
        :rpc_action_after_channel_response_hook,
        "ChannelHooks.afterChannelResponse"
      )

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      # Check that the hook is embedded in the executeActionChannelPush helper
      assert typescript =~ "executeActionChannelPush"

      assert typescript =~
               ~r/await ChannelHooks\.afterChannelResponse\(payload\["action"\], "error", error, processedConfig\);/
    end

    test "includes afterChannelResponse hook call for timeout response" do
      Application.put_env(
        :ash_typescript,
        :rpc_action_after_channel_response_hook,
        "ChannelHooks.afterChannelResponse"
      )

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ "executeActionChannelPush"

      assert typescript =~
               ~r/await ChannelHooks\.afterChannelResponse\(payload\["action"\], "timeout", undefined, processedConfig\);/
    end

    test "includes timeout parameter in channel push" do
      Application.put_env(
        :ash_typescript,
        :rpc_action_before_channel_push_hook,
        "ChannelHooks.beforePush"
      )

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ "executeActionChannelPush"
      assert typescript =~ "config.timeout"
    end

    test "uses custom channel hook context type when configured" do
      Application.put_env(
        :ash_typescript,
        :rpc_action_before_channel_push_hook,
        "ChannelHooks.beforePush"
      )

      Application.put_env(
        :ash_typescript,
        :rpc_action_channel_hook_context_type,
        "CustomChannelContext"
      )

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ "export type ActionChannelHookContext = CustomChannelContext;"
    end

    test "uses default Record<string, any> when channel context type not configured" do
      Application.put_env(
        :ash_typescript,
        :rpc_action_before_channel_push_hook,
        "ChannelHooks.beforePush"
      )

      Application.delete_env(:ash_typescript, :rpc_action_channel_hook_context_type)

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ "export type ActionChannelHookContext = Record<string, any>;"
    end
  end

  describe "TypeScript generation with channel validation hooks enabled" do
    test "exports ValidationChannelHookContext type alias when validation channel hooks configured" do
      Application.put_env(
        :ash_typescript,
        :rpc_validation_before_channel_push_hook,
        "ChannelHooks.beforeValidationPush"
      )

      Application.put_env(
        :ash_typescript,
        :rpc_validation_channel_hook_context_type,
        "ChannelHooks.ValidationContext"
      )

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~
               "export type ValidationChannelHookContext = ChannelHooks.ValidationContext;"
    end

    test "includes hookCtx in channel validation config when channel hooks enabled" do
      Application.put_env(
        :ash_typescript,
        :rpc_validation_before_channel_push_hook,
        "ChannelHooks.beforeValidationPush"
      )

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ ~r/hookCtx\?: ValidationChannelHookContext;/
    end

    test "includes beforeChannelPush hook call in channel validation function" do
      Application.put_env(
        :ash_typescript,
        :rpc_validation_before_channel_push_hook,
        "ChannelHooks.beforeValidationChannelPush"
      )

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ "executeValidationChannelPush"
      assert typescript =~ "if (ChannelHooks.beforeValidationChannelPush)"

      assert typescript =~
               ~r/processedConfig = await ChannelHooks\.beforeValidationChannelPush\(payload\["action"\], config\);/
    end

    test "includes afterChannelResponse hook call in channel validation function" do
      Application.put_env(
        :ash_typescript,
        :rpc_validation_after_channel_response_hook,
        "ChannelHooks.afterValidationChannelResponse"
      )

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ "executeValidationChannelPush"
      assert typescript =~ "if (ChannelHooks.afterValidationChannelResponse)"

      assert typescript =~
               ~r/await ChannelHooks\.afterValidationChannelResponse\(payload\["action"\], "ok", result, processedConfig\);/
    end

    test "uses custom validation channel hook context type when configured" do
      Application.put_env(
        :ash_typescript,
        :rpc_validation_before_channel_push_hook,
        "ChannelHooks.beforeValidationPush"
      )

      Application.put_env(
        :ash_typescript,
        :rpc_validation_channel_hook_context_type,
        "CustomValidationChannelContext"
      )

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~
               "export type ValidationChannelHookContext = CustomValidationChannelContext;"
    end
  end

  describe "TypeScript generation with channel hooks disabled" do
    test "does not export channel hook context types when no channel hooks configured" do
      Application.delete_env(:ash_typescript, :rpc_action_before_channel_push_hook)
      Application.delete_env(:ash_typescript, :rpc_action_after_channel_response_hook)
      Application.delete_env(:ash_typescript, :rpc_validation_before_channel_push_hook)
      Application.delete_env(:ash_typescript, :rpc_validation_after_channel_response_hook)

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      refute typescript =~ "export type ActionChannelHookContext"
      refute typescript =~ "export type ValidationChannelHookContext"
    end

    test "does not include hookCtx in channel config when no channel hooks configured" do
      Application.delete_env(:ash_typescript, :rpc_action_before_channel_push_hook)
      Application.delete_env(:ash_typescript, :rpc_action_after_channel_response_hook)

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      refute typescript =~ ~r/hookCtx\?: ActionChannelHookContext;/
    end

    test "uses simple config assignment when no beforeChannelPush hook" do
      Application.delete_env(:ash_typescript, :rpc_action_before_channel_push_hook)
      Application.delete_env(:ash_typescript, :rpc_validation_before_channel_push_hook)

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ "const processedConfig = config;"
      refute typescript =~ "await ChannelHooks.beforeChannelPush"
      refute typescript =~ "await ChannelHooks.beforeValidationChannelPush"
    end

    test "does not include afterChannelResponse hook call when not configured" do
      Application.delete_env(:ash_typescript, :rpc_action_after_channel_response_hook)
      Application.delete_env(:ash_typescript, :rpc_validation_after_channel_response_hook)

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      refute typescript =~ "await ChannelHooks.afterChannelResponse"
      refute typescript =~ "await ChannelHooks.afterValidationChannelResponse"
    end
  end

  describe "push settings from the config beforeChannelPush returns" do
    test "the action helper pushes with the returned config's timeout and handlers" do
      Application.put_env(
        :ash_typescript,
        :rpc_action_before_channel_push_hook,
        "ChannelHooks.beforeChannelPush"
      )

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()
      helper = channel_push_helper(typescript, "executeActionChannelPush")

      assert_uses_processed_config(helper)
    end

    test "the validation helper pushes with the returned config's timeout and handlers" do
      Application.put_env(
        :ash_typescript,
        :rpc_validation_before_channel_push_hook,
        "ChannelHooks.beforeValidationChannelPush"
      )

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()
      helper = channel_push_helper(typescript, "executeValidationChannelPush")

      assert_uses_processed_config(helper)
    end

    test "without beforeChannelPush the helpers push with the caller's timeout and handlers" do
      Application.delete_env(:ash_typescript, :rpc_action_before_channel_push_hook)
      Application.delete_env(:ash_typescript, :rpc_validation_before_channel_push_hook)

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      for name <- ["executeActionChannelPush", "executeValidationChannelPush"] do
        helper = channel_push_helper(typescript, name)

        assert helper =~ "const effectiveTimeout = timeout;"
        assert helper =~ "config.resultHandler(result);"
        assert helper =~ "(config.errorHandler\n        ? config.errorHandler"
        assert helper =~ "(config.timeoutHandler\n        ? config.timeoutHandler"
        refute helper =~ "processedConfig.resultHandler"
      end
    end
  end

  describe "channel functions" do
    test "channel functions return the push promise" do
      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ "\n  return executeActionChannelPush<"
      assert typescript =~ "\n  return executeValidationChannelPush<ValidationResult>("
      refute typescript =~ ~r/\n  executeActionChannelPush</
      refute typescript =~ ~r/\n  executeValidationChannelPush</
    end
  end

  defp channel_push_helper(typescript, name) do
    [_, rest] = String.split(typescript, "export async function #{name}<T>(", parts: 2)
    [helper | _] = String.split(rest, "\n}\n", parts: 2)
    helper
  end

  defp assert_uses_processed_config(helper) do
    assert helper =~ "const effectiveTimeout = processedConfig.timeout;"
    assert helper =~ "processedConfig.resultHandler(result);"

    assert helper =~
             "(processedConfig.errorHandler\n        ? processedConfig.errorHandler"

    assert helper =~
             "(processedConfig.timeoutHandler\n        ? processedConfig.timeoutHandler"

    refute helper =~ ~r/\bconfig\.(resultHandler|errorHandler|timeoutHandler)/
    refute helper =~ "const effectiveTimeout = timeout;"
  end

  describe "TypeScript generation with mixed channel hook configurations" do
    test "can have action channel hooks without validation channel hooks" do
      Application.put_env(
        :ash_typescript,
        :rpc_action_before_channel_push_hook,
        "ChannelHooks.beforePush"
      )

      Application.delete_env(:ash_typescript, :rpc_validation_before_channel_push_hook)
      Application.delete_env(:ash_typescript, :rpc_validation_after_channel_response_hook)

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ "export type ActionChannelHookContext"
      refute typescript =~ "export type ValidationChannelHookContext"
    end

    test "can have validation channel hooks without action channel hooks" do
      Application.delete_env(:ash_typescript, :rpc_action_before_channel_push_hook)
      Application.delete_env(:ash_typescript, :rpc_action_after_channel_response_hook)

      Application.put_env(
        :ash_typescript,
        :rpc_validation_before_channel_push_hook,
        "ChannelHooks.beforeValidationPush"
      )

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      refute typescript =~ "export type ActionChannelHookContext"
      assert typescript =~ "export type ValidationChannelHookContext"
    end

    test "can have only beforeChannelPush hooks without afterChannelResponse hooks" do
      Application.put_env(
        :ash_typescript,
        :rpc_action_before_channel_push_hook,
        "ChannelHooks.beforeChannelPush"
      )

      Application.delete_env(:ash_typescript, :rpc_action_after_channel_response_hook)

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ "if (ChannelHooks.beforeChannelPush)"
      refute typescript =~ "ChannelHooks.afterChannelResponse"
    end

    test "can have only afterChannelResponse hooks without beforeChannelPush hooks" do
      Application.delete_env(:ash_typescript, :rpc_action_before_channel_push_hook)

      Application.put_env(
        :ash_typescript,
        :rpc_action_after_channel_response_hook,
        "ChannelHooks.afterChannelResponse"
      )

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ "if (ChannelHooks.afterChannelResponse)"
      assert typescript =~ "const processedConfig = config;"
      refute typescript =~ "if (ChannelHooks.beforeChannelPush)"
    end
  end

  # config/config.exs sets every hook, so each case removes its sibling: one
  # hook of a kind on its own exports the context type and adds hookCtx.
  describe "a single channel hook enables its kind's hook context" do
    for {hook, sibling, context} <- [
          {:rpc_action_before_channel_push_hook, :rpc_action_after_channel_response_hook,
           "ActionChannelHookContext"},
          {:rpc_action_after_channel_response_hook, :rpc_action_before_channel_push_hook,
           "ActionChannelHookContext"},
          {:rpc_validation_before_channel_push_hook, :rpc_validation_after_channel_response_hook,
           "ValidationChannelHookContext"},
          {:rpc_validation_after_channel_response_hook, :rpc_validation_before_channel_push_hook,
           "ValidationChannelHookContext"}
        ] do
      test "#{hook} alone" do
        Application.put_env(:ash_typescript, unquote(hook), "ChannelHooks.hook")
        Application.delete_env(:ash_typescript, unquote(sibling))

        {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

        assert typescript =~ "export type #{unquote(context)} ="
        assert typescript =~ "hookCtx?: #{unquote(context)};"
      end
    end

    test "the validation context type defaults to Record<string, any>" do
      Application.delete_env(:ash_typescript, :rpc_validation_channel_hook_context_type)

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ "export type ValidationChannelHookContext = Record<string, any>;"
    end
  end
end
