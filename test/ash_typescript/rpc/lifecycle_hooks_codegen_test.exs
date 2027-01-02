# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.LifecycleHooksCodegenTest do
  use ExUnit.Case

  alias AshTypescript.Test.TestHelpers

  @moduletag :ash_typescript

  setup do
    Application.put_env(:ash_typescript, :enable_namespace_files, false)

    TestHelpers.restore_application_env_on_exit(TestHelpers.rpc_hook_config_keys())
  end

  describe "TypeScript generation with action hooks enabled" do
    test "exports ActionHookContext type alias when action hooks configured" do
      Application.put_env(
        :ash_typescript,
        :rpc_action_before_request_hook,
        "MyHooks.beforeAction"
      )

      Application.put_env(:ash_typescript, :rpc_action_hook_context_type, "MyHooks.ActionContext")

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ "export type ActionHookContext = MyHooks.ActionContext;"
    end

    test "includes hookCtx in RPC action config when action hooks enabled" do
      Application.put_env(
        :ash_typescript,
        :rpc_action_before_request_hook,
        "MyHooks.beforeAction"
      )

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ ~r/hookCtx\?: ActionHookContext;/
    end

    test "includes beforeRequest hook call in RPC action function" do
      Application.put_env(
        :ash_typescript,
        :rpc_action_before_request_hook,
        "MyHooks.beforeAction"
      )

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ ~r/if \(MyHooks\.beforeAction\)/
      assert typescript =~ ~r/await MyHooks\.beforeAction\(payload\["action"\], config\)/
    end

    test "includes afterRequest hook call with correct parameters" do
      Application.put_env(:ash_typescript, :rpc_action_after_request_hook, "MyHooks.afterAction")

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ ~r/if \(MyHooks\.afterAction\)/

      assert typescript =~
               ~r/await MyHooks\.afterAction\(payload\["action"\], response, result, processedConfig\)/
    end

    test "includes config merging with correct precedence" do
      Application.put_env(
        :ash_typescript,
        :rpc_action_before_request_hook,
        "MyHooks.beforeAction"
      )

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      # config (direct) should come last to take precedence over processedConfig (from hook)
      assert typescript =~ "executeActionRpcRequest"
      assert typescript =~ ~r/\.\.\.processedConfig\.headers,\s*\.\.\.config\.headers,/
      assert typescript =~ ~r/\.\.\.processedConfig\.fetchOptions,\s*\.\.\.config\.fetchOptions,/
    end

    test "includes customFetch with correct precedence" do
      Application.put_env(
        :ash_typescript,
        :rpc_action_before_request_hook,
        "MyHooks.beforeAction"
      )

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ "executeActionRpcRequest"
      assert typescript =~ "config.customFetch || processedConfig.customFetch || fetch"
    end

    # Run against real responses in test/ts/runRpcRequestTests.ts.
    test "the action and validation helpers read a non-2xx response's RPC failure" do
      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      line =
        "const result = response.ok ? await response.json() : await readRpcFailure(response);"

      assert length(String.split(typescript, line)) == 3
      assert length(String.split(typescript, "async function readRpcFailure(")) == 2
    end

    test "the RPC failure is recognised by its formatted keys" do
      manifest =
        AshTypescript.Manifest.redecorate(AshTypescript.manifest(),
          output_formatter: :pascal_case
        )

      {:ok, typescript} =
        AshTypescript.Test.CodegenTestHelper.generate_all_content(:ash_typescript,
          manifest: manifest
        )

      assert typescript =~
               "return body?.Success === false && Array.isArray(body.Errors) ? body : null;"
    end

    test "uses custom hook context type when configured" do
      Application.put_env(
        :ash_typescript,
        :rpc_action_before_request_hook,
        "MyHooks.beforeAction"
      )

      Application.put_env(:ash_typescript, :rpc_action_hook_context_type, "CustomActionContext")

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ "export type ActionHookContext = CustomActionContext;"
    end

    test "uses default Record<string, any> when context type not configured" do
      Application.put_env(
        :ash_typescript,
        :rpc_action_before_request_hook,
        "MyHooks.beforeAction"
      )

      Application.delete_env(:ash_typescript, :rpc_action_hook_context_type)

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ "export type ActionHookContext = Record<string, any>;"
    end
  end

  describe "TypeScript generation with validation hooks enabled" do
    test "exports ValidationHookContext type alias when validation hooks configured" do
      Application.put_env(
        :ash_typescript,
        :rpc_validation_before_request_hook,
        "MyHooks.beforeValidation"
      )

      Application.put_env(
        :ash_typescript,
        :rpc_validation_hook_context_type,
        "MyHooks.ValidationContext"
      )

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ "export type ValidationHookContext = MyHooks.ValidationContext;"
    end

    test "includes hookCtx in validation config when validation hooks enabled" do
      Application.put_env(
        :ash_typescript,
        :rpc_validation_before_request_hook,
        "MyHooks.beforeValidation"
      )

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ ~r/async function validate.*?\{[^}]*hookCtx\?: ValidationHookContext;/s
    end

    test "includes beforeValidationRequest hook call in validation function" do
      Application.put_env(
        :ash_typescript,
        :rpc_validation_before_request_hook,
        "MyHooks.beforeValidation"
      )

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ ~r/if \(MyHooks\.beforeValidation\)/
      assert typescript =~ ~r/await MyHooks\.beforeValidation\(payload\["action"\], config\)/
    end

    test "includes afterValidationRequest hook call in validation function" do
      Application.put_env(
        :ash_typescript,
        :rpc_validation_after_request_hook,
        "MyHooks.afterValidation"
      )

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ ~r/if \(MyHooks\.afterValidation\)/

      assert typescript =~
               ~r/await MyHooks\.afterValidation\(payload\["action"\], response, result, processedConfig\)/
    end

    test "uses custom validation hook context type when configured" do
      Application.put_env(
        :ash_typescript,
        :rpc_validation_before_request_hook,
        "MyHooks.beforeValidation"
      )

      Application.put_env(
        :ash_typescript,
        :rpc_validation_hook_context_type,
        "CustomValidationContext"
      )

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ "export type ValidationHookContext = CustomValidationContext;"
    end
  end

  describe "TypeScript generation with hooks disabled" do
    test "does not export hook context types when no hooks configured" do
      Application.delete_env(:ash_typescript, :rpc_action_before_request_hook)
      Application.delete_env(:ash_typescript, :rpc_action_after_request_hook)
      Application.delete_env(:ash_typescript, :rpc_validation_before_request_hook)
      Application.delete_env(:ash_typescript, :rpc_validation_after_request_hook)

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      refute typescript =~ "export type ActionHookContext"
      refute typescript =~ "export type ValidationHookContext"
    end

    test "does not include hookCtx in config when no hooks configured" do
      Application.delete_env(:ash_typescript, :rpc_action_before_request_hook)
      Application.delete_env(:ash_typescript, :rpc_action_after_request_hook)

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      refute typescript =~ ~r/hookCtx\?: ActionHookContext;/
    end

    test "uses simple config assignment when no beforeRequest hook" do
      Application.delete_env(:ash_typescript, :rpc_action_before_request_hook)
      Application.delete_env(:ash_typescript, :rpc_validation_before_request_hook)

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ "const processedConfig = config;"
      refute typescript =~ ~r/processedConfig = await \w+\.beforeAction\(/
      refute typescript =~ ~r/processedConfig = await \w+\.beforeValidation\(/
    end
  end

  describe "TypeScript generation with mixed hook configurations" do
    test "can have action hooks without validation hooks" do
      Application.put_env(
        :ash_typescript,
        :rpc_action_before_request_hook,
        "MyHooks.beforeAction"
      )

      Application.delete_env(:ash_typescript, :rpc_validation_before_request_hook)
      Application.delete_env(:ash_typescript, :rpc_validation_after_request_hook)

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ "export type ActionHookContext"
      refute typescript =~ "export type ValidationHookContext"
    end

    test "can have validation hooks without action hooks" do
      Application.delete_env(:ash_typescript, :rpc_action_before_request_hook)
      Application.delete_env(:ash_typescript, :rpc_action_after_request_hook)

      Application.put_env(
        :ash_typescript,
        :rpc_validation_before_request_hook,
        "MyHooks.beforeValidation"
      )

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      refute typescript =~ "export type ActionHookContext"
      assert typescript =~ "export type ValidationHookContext"
    end

    test "can have only beforeRequest hooks without afterRequest hooks" do
      Application.put_env(
        :ash_typescript,
        :rpc_action_before_request_hook,
        "MyHooks.beforeAction"
      )

      Application.delete_env(:ash_typescript, :rpc_action_after_request_hook)

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ ~r/if \(MyHooks\.beforeAction\)/
      refute typescript =~ "RpcHooks.afterActionRequest"
    end

    test "can have only afterRequest hooks without beforeRequest hooks" do
      Application.delete_env(:ash_typescript, :rpc_action_before_request_hook)
      Application.put_env(:ash_typescript, :rpc_action_after_request_hook, "MyHooks.afterAction")

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ ~r/if \(MyHooks\.afterAction\)/
      assert typescript =~ "const processedConfig = config;"
    end
  end

  # config/config.exs sets every hook, so each case removes its sibling: one
  # hook of a kind on its own exports the context type and adds hookCtx.
  describe "a single hook enables its kind's hook context" do
    for {hook, sibling, context} <- [
          {:rpc_action_before_request_hook, :rpc_action_after_request_hook, "ActionHookContext"},
          {:rpc_action_after_request_hook, :rpc_action_before_request_hook, "ActionHookContext"},
          {:rpc_validation_before_request_hook, :rpc_validation_after_request_hook,
           "ValidationHookContext"},
          {:rpc_validation_after_request_hook, :rpc_validation_before_request_hook,
           "ValidationHookContext"}
        ] do
      test "#{hook} alone" do
        Application.put_env(:ash_typescript, unquote(hook), "MyHooks.hook")
        Application.delete_env(:ash_typescript, unquote(sibling))

        {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

        assert typescript =~ "export type #{unquote(context)} ="
        assert typescript =~ "hookCtx?: #{unquote(context)};"
      end
    end

    test "the validation context type defaults to Record<string, any>" do
      Application.delete_env(:ash_typescript, :rpc_validation_hook_context_type)

      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ "export type ValidationHookContext = Record<string, any>;"
    end
  end

  # A context type is only used where a hook of its kind can read it: without
  # one, the config interface keeps Record<string, any>, so an unimported
  # context type can't break compilation.
  describe "config interface hookCtx" do
    for {interface, context_key, hooks} <- [
          {"ActionConfig", :rpc_action_hook_context_type,
           [:rpc_action_before_request_hook, :rpc_action_after_request_hook]},
          {"ValidationConfig", :rpc_validation_hook_context_type,
           [:rpc_validation_before_request_hook, :rpc_validation_after_request_hook]},
          {"ActionChannelConfig", :rpc_action_channel_hook_context_type,
           [:rpc_action_before_channel_push_hook, :rpc_action_after_channel_response_hook]},
          {"ValidationChannelConfig", :rpc_validation_channel_hook_context_type,
           [
             :rpc_validation_before_channel_push_hook,
             :rpc_validation_after_channel_response_hook
           ]}
        ] do
      test "a context type without a hook doesn't type #{interface}.hookCtx" do
        Application.put_env(:ash_typescript, unquote(context_key), "Missing.Ctx")
        Enum.each(unquote(hooks), &Application.delete_env(:ash_typescript, &1))

        {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

        assert config_interface(typescript, unquote(interface)) =~
                 "hookCtx?: Record<string, any> | undefined;"

        refute typescript =~ "Missing.Ctx"
      end

      test "a context type with a hook types #{interface}.hookCtx" do
        Application.put_env(:ash_typescript, unquote(context_key), "Present.Ctx")
        Application.put_env(:ash_typescript, hd(unquote(hooks)), "Hooks.hook")

        {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

        assert config_interface(typescript, unquote(interface)) =~
                 "hookCtx?: Present.Ctx | undefined;"
      end
    end
  end

  defp config_interface(typescript, name) do
    [_, rest] = String.split(typescript, "export interface #{name} {", parts: 2)
    [interface | _] = String.split(rest, "\n}\n", parts: 2)
    interface
  end
end
