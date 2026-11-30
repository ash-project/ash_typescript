# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.LoadRestrictionsTest do
  # The load-restriction case ash_rpc's suite has no fixture for yet: a
  # calculation of an embedded resource reached through a relationship. The
  # rest of the runtime side is ash_rpc's load_restrictions_test.exs; the DSL
  # conversion is checked in manifest/decorator_test.exs.
  use ExUnit.Case
  import AshTypescript.Test.TestHelpers, only: [rpc_runtime: 0]

  alias AshRpc.Pipeline

  @moduletag :ash_typescript

  describe "nested scalar loads - CVE-3210" do
    test "rejects a nested embedded calculation with and without a query envelope" do
      # allowed_loads: [:user, comments: [:todo]] - comments.comment_metadata is not allowed.
      # The two forms request the same fields and must be answered identically;
      # enforcement rides along with field selection rather than inspecting the
      # built %Ash.Query{}, which placed envelope loads in load_through.
      plain = %{
        "action" => "list_todos_allow_nested",
        "fields" => ["id", %{"comments" => ["id", %{"commentMetadata" => ["displayCategory"]}]}]
      }

      envelope = %{
        "action" => "list_todos_allow_nested",
        "fields" => [
          "id",
          %{"comments" => %{"fields" => ["id", %{"commentMetadata" => ["displayCategory"]}]}}
        ]
      }

      conn = %Plug.Conn{}

      assert {:error, {:load_not_allowed, plain_disallowed}} =
               Pipeline.parse_request(rpc_runtime(), AshRpc.Context.from_source(conn), plain)

      assert {:error, {:load_not_allowed, envelope_disallowed}} =
               Pipeline.parse_request(rpc_runtime(), AshRpc.Context.from_source(conn), envelope)

      assert Enum.any?(plain_disallowed, &(:comment_metadata in &1))
      assert Enum.any?(envelope_disallowed, &(:comment_metadata in &1))
    end
  end

  # ============================================================================
  # PAGINATION TESTS - Run action tests with offset/keyset pagination
  # ============================================================================
end
