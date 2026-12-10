# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.RpcIdentitiesTest do
  @moduledoc """
  The generated identity types of update/destroy actions, and one request whose
  invalid_identity error names Subscription's mapped identity fields.
  """
  use ExUnit.Case, async: false

  alias AshTypescript.Test.TestHelpers

  # Snapshot the global config this module mutates so it cannot leak into
  # later test modules, and generate once with namespace files off.
  setup_all do
    AshTypescript.Test.TestHelpers.restore_application_env_on_exit([:enable_namespace_files])
    Application.put_env(:ash_typescript, :enable_namespace_files, false)

    {:ok, generated_content} =
      AshTypescript.Test.CodegenTestHelper.generate_all_content()

    {:ok, generated: generated_content}
  end

  describe "identity-based update actions" do
    setup do
      conn = TestHelpers.build_rpc_conn()

      %{"success" => true, "data" => user} =
        AshRpc.run_action(AshTypescript.RpcProfile, conn, %{
          "action" => "create_user",
          "input" => %{
            "name" => "Identity Test User",
            "email" => "identity-test-#{:rand.uniform(100_000)}@example.com"
          },
          "fields" => ["id", "name", "email"]
        })

      %{conn: conn, user: user}
    end

    test "invalid_identity error applies field_names mapping for client-facing names", %{
      conn: conn,
      user: user
    } do
      %{"success" => true, "data" => _subscription} =
        AshRpc.run_action(AshTypescript.RpcProfile, conn, %{
          "action" => "create_subscription",
          "input" => %{
            "userId" => user["id"],
            "plan" => "premium",
            "isActive" => true,
            "isTrial" => false
          },
          "fields" => ["id", "userId", "isActive"]
        })

      result =
        AshRpc.run_action(AshTypescript.RpcProfile, conn, %{
          "action" => "update_subscription_by_user_status",
          "identity" => %{
            "userId" => user["id"],
            "isActiv" => true
          },
          "input" => %{"plan" => "basic"},
          "fields" => ["id", "plan"]
        })

      assert %{"success" => false, "errors" => [error]} = result
      assert error["type"] == "invalid_identity"

      assert error["vars"]["expectedKeys"] == "userId, isActive"

      assert error["vars"]["providedKeys"] |> String.split(", ") |> Enum.sort() ==
               ["isActiv", "userId"]

      assert "userId" in error["details"]["expectedKeys"]
      assert "isActive" in error["details"]["expectedKeys"]
      refute "isActive?" in error["details"]["expectedKeys"]
      refute "is_active?" in error["details"]["expectedKeys"]
    end
  end

  describe "TypeScript codegen generates correct types" do
    test "update_user has identity: UUID", %{generated: generated} do
      assert generated =~ ~r/function updateUser.*identity: UUID;/s
    end

    test "update_user_by_identity has identity union type", %{generated: generated} do
      assert generated =~
               ~r/function updateUserByIdentity.*identity: UUID \| \{ email: string \};/s
    end

    test "update_user_by_email has identity: { email: string }", %{generated: generated} do
      assert generated =~ ~r/function updateUserByEmail.*identity: \{ email: string \};/s
    end

    test "update_me has no identity field", %{generated: generated} do
      if match = Regex.run(~r/function updateMe[^{]+\{([^}]+)\}/, generated) do
        config_content = Enum.at(match, 1)
        refute config_content =~ "identity"
      end
    end
  end
end
