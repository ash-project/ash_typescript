# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.RpcRunActionCrudTest do
  # The CRUD cases ash_rpc's suite does not reach yet: a create that loads a
  # to-one relationship. The rest is tested there (run_action_test.exs).
  use ExUnit.Case, async: false
  alias AshTypescript.Test.TestHelpers

  describe "create actions" do
    setup do
      conn = TestHelpers.build_rpc_conn()

      # Create a user for relationship testing
      %{"success" => true, "data" => user} =
        AshRpc.run_action(AshTypescript.RpcProfile, conn, %{
          "action" => "create_user",
          "input" => %{
            "name" => "Jane Doe",
            "email" => "jane@example.com"
          },
          "fields" => ["id", "name", "email"]
        })

      %{conn: conn, user: user}
    end

    test "processes relationships in create actions", %{conn: conn, user: user} do
      result =
        AshRpc.run_action(AshTypescript.RpcProfile, conn, %{
          "action" => "create_todo",
          "input" => %{
            "title" => "Todo with User",
            "userId" => user["id"]
          },
          "fields" => ["id", "title", %{"user" => ["id", "name"]}]
        })

      assert result["success"] == true
      todo = result["data"]

      # Verify created todo has attributes and loaded relationship
      assert Map.has_key?(todo, "user")
      assert todo["title"] == "Todo with User"

      user_data = todo["user"]
      assert user_data["id"] == user["id"]
      assert user_data["name"] == "Jane Doe"
      # Should not have "email" field
      refute Map.has_key?(user_data, "email")
    end
  end
end
