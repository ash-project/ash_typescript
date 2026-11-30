# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.RpcRunActionLtreeTest do
  use ExUnit.Case, async: false
  alias AshTypescript.Test.TestHelpers

  describe "AshPostgres.Ltree constraint scenarios" do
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

    test "flexible hierarchy accepts array input", %{conn: conn, user: user} do
      result =
        AshRpc.run_action(AshTypescript.RpcProfile, conn, %{
          "action" => "create_todo",
          "input" => %{
            "title" => "Flexible Hierarchy Array",
            "hierarchy" => ["projects", "web", "backend", "api"],
            "userId" => user["id"],
            "autoComplete" => false
          },
          "fields" => ["id", "title", "hierarchy"]
        })

      assert result["success"] == true
      todo = result["data"]

      assert todo["title"] == "Flexible Hierarchy Array"
      assert todo["hierarchy"] == ["projects", "web", "backend", "api"]
      assert Map.has_key?(todo, "id")
    end

    test "strict hierarchy rejects string input", %{conn: conn, user: user} do
      result =
        AshRpc.run_action(AshTypescript.RpcProfile, conn, %{
          "action" => "create_todo",
          "input" => %{
            "title" => "Strict Hierarchy String",
            "strictHierarchy" => "projects.mobile.android.fragments",
            "userId" => user["id"],
            "autoComplete" => false
          },
          "fields" => ["id", "title", "strictHierarchy"]
        })

      assert result["success"] == false
      assert is_list(result["errors"])
      [error | _] = result["errors"]
      # This is a validation error for invalid attribute format
      assert error["type"] == "invalid_attribute"

      assert String.contains?(
               error["message"],
               "String input casting is not supported when the :escape? constraint is enabled"
             )
    end

    test "both hierarchy fields work together", %{conn: conn, user: user} do
      result =
        AshRpc.run_action(AshTypescript.RpcProfile, conn, %{
          "action" => "create_todo",
          "input" => %{
            "title" => "Both Hierarchies",
            "hierarchy" => "flexible.string.input",
            "strictHierarchy" => ["strict", "array", "input"],
            "userId" => user["id"],
            "autoComplete" => false
          },
          "fields" => ["id", "title", "hierarchy", "strictHierarchy"]
        })

      assert result["success"] == true
      todo = result["data"]

      assert todo["title"] == "Both Hierarchies"
      assert todo["hierarchy"] == ["flexible", "string", "input"]
      assert todo["strictHierarchy"] == ["strict", "array", "input"]
      assert Map.has_key?(todo, "id")
    end
  end
end
