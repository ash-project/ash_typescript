# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.EndpointConfigurationTest do
  use ExUnit.Case, async: false

  # Snapshot the global config this module mutates so it cannot leak into
  # later test modules.
  setup_all do
    AshTypescript.Test.TestHelpers.restore_application_env_on_exit([:enable_namespace_files])
  end

  alias AshTypescript.Rpc.Codegen

  setup do
    Application.put_env(:ash_typescript, :enable_namespace_files, false)
    :ok
  end

  describe "format_endpoint_for_typescript/1" do
    test "formats string endpoint as quoted literal" do
      assert Codegen.format_endpoint_for_typescript("/rpc/run") == "\"/rpc/run\""
    end

    test "formats custom string endpoint as quoted literal" do
      assert Codegen.format_endpoint_for_typescript("http://localhost:4000/api/rpc") ==
               "\"http://localhost:4000/api/rpc\""
    end

    test "formats runtime expression as-is" do
      assert Codegen.format_endpoint_for_typescript({:runtime_expr, "getRunEndpoint()"}) ==
               "getRunEndpoint()"
    end

    test "formats namespaced runtime expression as-is" do
      assert Codegen.format_endpoint_for_typescript(
               {:runtime_expr, "CustomTypes.getRunEndpoint()"}
             ) == "CustomTypes.getRunEndpoint()"
    end

    test "formats deeply namespaced runtime expression as-is" do
      assert Codegen.format_endpoint_for_typescript(
               {:runtime_expr, "Config.Endpoints.getRunEndpoint()"}
             ) == "Config.Endpoints.getRunEndpoint()"
    end
  end

  describe "integration with codegen" do
    test "generates correct TypeScript with string endpoints" do
      {:ok, generated} =
        AshTypescript.Test.CodegenTestHelper.generate_all_content(:ash_typescript,
          run_endpoint: "/rpc/run",
          validate_endpoint: "/rpc/validate"
        )

      assert generated =~ ~r/function executeActionRpcRequest.*?fetch.*?"\/rpc\/run"/s
      assert generated =~ ~r/function executeValidationRpcRequest.*?fetch.*?"\/rpc\/validate"/s
    end

    test "falls back to the default endpoints when neither is set" do
      # The codegen mix task always passes both keys, `nil` when neither the flag
      # nor the config sets them.
      {:ok, generated} =
        AshTypescript.Test.CodegenTestHelper.generate_all_content(:ash_typescript,
          run_endpoint: nil,
          validate_endpoint: nil
        )

      assert generated =~ ~r/function executeActionRpcRequest.*?fetch.*?"\/rpc\/run"/s
      assert generated =~ ~r/function executeValidationRpcRequest.*?fetch.*?"\/rpc\/validate"/s
    end

    test "falls back to the configured endpoints when the opts don't set them" do
      AshTypescript.Test.TestHelpers.restore_application_env_on_exit([
        :run_endpoint,
        :validate_endpoint
      ])

      Application.put_env(:ash_typescript, :run_endpoint, "/api/rpc/run")
      Application.put_env(:ash_typescript, :validate_endpoint, "/api/rpc/validate")

      {:ok, generated} =
        AshTypescript.Test.CodegenTestHelper.generate_all_content(:ash_typescript)

      assert generated =~ ~r/function executeActionRpcRequest.*?fetch.*?"\/api\/rpc\/run"/s

      assert generated =~
               ~r/function executeValidationRpcRequest.*?fetch.*?"\/api\/rpc\/validate"/s
    end

    test "generates correct TypeScript with runtime expression endpoints" do
      {:ok, generated} =
        AshTypescript.Test.CodegenTestHelper.generate_all_content(:ash_typescript,
          run_endpoint: {:runtime_expr, "CustomTypes.getRunEndpoint()"},
          validate_endpoint: {:runtime_expr, "CustomTypes.getValidateEndpoint()"}
        )

      assert generated =~
               ~r/function executeActionRpcRequest.*?fetch.*?CustomTypes\.getRunEndpoint\(\)/s

      assert generated =~
               ~r/function executeValidationRpcRequest.*?fetch.*?CustomTypes\.getValidateEndpoint\(\)/s

      refute generated =~ ~r/fetch.*?"CustomTypes/
    end

    test "generates correct TypeScript with mixed endpoint types" do
      {:ok, generated} =
        AshTypescript.Test.CodegenTestHelper.generate_all_content(:ash_typescript,
          run_endpoint: {:runtime_expr, "CustomTypes.getRunEndpoint()"},
          validate_endpoint: "/rpc/validate"
        )

      assert generated =~
               ~r/function executeActionRpcRequest.*?fetch.*?CustomTypes\.getRunEndpoint\(\)/s

      assert generated =~ ~r/function executeValidationRpcRequest.*?fetch.*?"\/rpc\/validate"/s
    end
  end
end
