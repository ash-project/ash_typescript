# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.RpcRunActionAggregatesTest do
  # The aggregate cases ash_rpc's suite does not reach yet; the rest of
  # run_action's aggregate behaviour is tested there (aggregates_test.exs).
  use ExUnit.Case, async: false
  alias AshTypescript.Test.TestHelpers

  describe "an unknown field" do
    setup do
      conn = TestHelpers.build_rpc_conn()
      %{conn: conn}
    end

    test "selected with an empty list is unknown_field", %{conn: conn} do
      result =
        AshRpc.run_action(AshTypescript.RpcProfile, conn, %{
          "action" => "list_todos",
          "fields" => [%{"latestComment" => []}]
        })

      assert result["success"] == false
      assert is_list(result["errors"])
      [error | _] = result["errors"]
      assert error["type"] == "unknown_field"
      assert List.first(error["fields"]) == "latestComment"
    end
  end
end
