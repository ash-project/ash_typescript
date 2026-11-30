# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.RpcRunActionCalculationsTest do
  # The calculation cases ash_rpc's suite does not reach yet: boolean and
  # untyped-map calculation arguments. The rest is tested there
  # (calculations_test.exs), and the selection shapes in
  # requested_fields_processor_test.exs.
  use ExUnit.Case, async: false
  alias AshTypescript.Test.TestHelpers

  describe "calculation arguments handling" do
    setup do
      conn = TestHelpers.build_rpc_conn()

      # Create test data
      %{"success" => true, "data" => user} =
        AshRpc.run_action(AshTypescript.RpcProfile, conn, %{
          "action" => "create_user",
          "input" => %{
            "name" => "Args User",
            "email" => "args@example.com"
          },
          "fields" => ["id"]
        })

      %{"success" => true, "data" => todo} =
        AshRpc.run_action(AshTypescript.RpcProfile, conn, %{
          "action" => "create_todo",
          "input" => %{
            "title" => "Args Todo",
            "userId" => user["id"],
            "autoComplete" => false
          },
          "fields" => ["id"]
        })

      %{conn: conn, user: user, todo: todo}
    end

    test "processes calculation with multiple argument types", %{conn: conn} do
      result =
        AshRpc.run_action(AshTypescript.RpcProfile, conn, %{
          "action" => "list_todos",
          "fields" => [
            %{
              "self" => %{
                "args" => %{
                  "prefix" => "test",
                  "count" => 42,
                  "enabled" => true,
                  "data" => %{"nested" => "value"}
                },
                "fields" => ["id", "title"]
              }
            }
          ]
        })

      assert result["success"] == true
      assert is_list(result["data"])

      # Find our test todo
      test_todo =
        Enum.find(result["data"], fn todo ->
          Map.has_key?(todo, "self") && todo["self"] &&
            Map.has_key?(todo["self"], "title")
        end)

      assert test_todo != nil
      assert Map.has_key?(test_todo, "self")

      self_result = test_todo["self"]
      assert Map.has_key?(self_result, "id")
      assert Map.has_key?(self_result, "title")
    end
  end
end
