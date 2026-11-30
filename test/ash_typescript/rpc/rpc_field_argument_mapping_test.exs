# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.FieldArgumentMappingTest do
  # One request using both of User's name DSL options (field_names and
  # argument_names) over the wire. The names themselves are checked on the
  # decoration in rpc_mapping_source_test.exs and manifest/decorator_test.exs.
  use ExUnit.Case, async: true
  alias AshTypescript.Test.User

  setup do
    conn = %Plug.Conn{
      assigns: %{
        ash_actor: nil,
        ash_tenant: "test_tenant"
      }
    }

    {:ok, conn: conn}
  end

  describe "mixed field and argument mapping" do
    test "action with both mapped fields and arguments", %{conn: conn} do
      # Test an action that uses both mapped field names and argument names

      # First create a user with a mapped field
      _user =
        User
        |> Ash.Changeset.for_create(:create, %{
          name: "Charlie Brown",
          email: "charlie@example.com",
          address_line_1: "987 Birch Lane"
        })
        |> Ash.create!(tenant: "test_tenant")

      # Use read_with_invalid_arg (which has mapped argument) and request mapped field names
      result =
        AshRpc.run_action(AshTypescript.RpcProfile, conn, %{
          "action" => "read_with_invalid_arg",
          "resource" => "User",
          "input" => %{
            # Mapped argument name
            "isActive" => true
          },
          # Mapped field name in output
          "fields" => ["id", "name", "email", "addressLine1"]
        })

      assert %{"success" => true, "data" => users} = result

      # Verify we get users back with mapped field names
      charlie = Enum.find(users, &(&1["name"] == "Charlie Brown"))
      assert charlie
      assert charlie["addressLine1"] == "987 Birch Lane"
      refute Map.has_key?(charlie, "address_line_1")
    end
  end
end
