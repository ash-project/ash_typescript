# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.StructuredFilterRejectionsTest do
  @moduledoc """
  Filters on structured fields that the generated `TodoFilterInput` leaves out
  (paired with `test/ts/shouldFail/structuredFilters.ts`): the runtime rejects
  them too. The values the types accept (`test/ts/shouldPass/structuredFilters.ts`)
  are run against the runtime by `ts_runtime_validation_test.exs`.
  """
  use ExUnit.Case, async: false
  alias AshTypescript.Test.TestHelpers

  setup do
    %{conn: TestHelpers.build_rpc_conn()}
  end

  defp filter(conn, filter) do
    AshRpc.run_action(AshTypescript.RpcProfile, conn, %{
      "action" => "list_todos",
      "fields" => ["id", "title"],
      "filter" => filter
    })
  end

  defp error!(conn, f) do
    assert %{"success" => false, "errors" => [error | _]} = filter(conn, f)
    error
  end

  describe "union with scalar members" do
    test "the internal member name is not accepted", %{conn: conn} do
      error = error!(conn, %{"content" => %{"eq" => %{"priority_value" => 8}}})
      assert error["type"] == "invalid_union_input"
      assert error["path"] == ["filter", "content", "eq"]
    end
  end

  describe "union with an embedded resource member" do
    # A record sent over the wire gets its own generated id and defaults, so
    # it can never equal a stored one.
    test "eq with an embedded member is an invalid_filter_value", %{conn: conn} do
      error = error!(conn, %{"content" => %{"eq" => %{"text" => %{"text" => "hello"}}}})
      assert error["type"] == "invalid_filter_value"
      assert error["path"] == ["filter", "content", "eq"]
    end
  end

  describe "embedded resources" do
    test "eq, notEq, in and has are unknown operators", %{conn: conn} do
      for filter <- [
            %{"metadata" => %{"eq" => %{"category" => "home"}}},
            %{"metadata" => %{"notEq" => %{"category" => "home"}}},
            %{"metadata" => %{"in" => [%{"category" => "home"}]}},
            %{"metadataHistory" => %{"has" => %{"category" => "home"}}}
          ] do
        error = error!(conn, filter)
        assert error["type"] == "unknown_filter_operator", inspect(filter)
      end
    end
  end

  describe "operators the generated types leave out" do
    test "an ordering operator on a union is rejected", %{conn: conn} do
      error = error!(conn, %{"content" => %{"lessThan" => %{"priorityValue" => 9}}})
      assert error["type"] == "unknown_filter_operator"
    end

    test "an ordering operator on a typed map is rejected", %{conn: conn} do
      error = error!(conn, %{"options" => %{"greaterThan" => %{"priority" => 1}}})
      assert error["type"] == "unknown_filter_operator"
    end

    test "eq on a calculation returning a resource is rejected", %{conn: conn} do
      error = error!(conn, %{"creator" => %{"eq" => %{"name" => "x"}}})
      assert error["type"] == "unknown_filter_operator"
    end
  end
end
