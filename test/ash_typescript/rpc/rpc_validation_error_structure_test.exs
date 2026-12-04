# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.RpcValidationErrorStructureTest do
  # A multi-error validate_action through AshTypescript.RpcProfile returns
  # errors in the AshRpc.Error shape. ash_rpc's validation_test.exs pins each
  # error exactly.
  use ExUnit.Case, async: true
  alias AshTypescript.Test.TestHelpers

  @moduletag :ash_typescript

  describe "error structure completeness" do
    test "all validation errors include required error fields" do
      conn = TestHelpers.build_rpc_conn()

      # Create a validation with multiple errors
      result =
        AshRpc.validate_action(AshTypescript.RpcProfile, conn, %{
          "action" => "create_todo",
          "input" => %{
            # Invalid type for title
            "title" => 123,
            # Invalid enum for priority
            "priority" => "invalid",
            # Missing required userId
            "autoComplete" => false
          }
        })

      assert result["success"] == false
      assert is_list(result["errors"])
      assert result["errors"] != []

      # Every error should have the required structure
      for error <- result["errors"] do
        # Required fields from AshRpc.Error protocol
        assert Map.has_key?(error, "type"), "Error missing 'type' field: #{inspect(error)}"

        assert Map.has_key?(error, "message"),
               "Error missing 'message' field: #{inspect(error)}"

        assert Map.has_key?(error, "shortMessage"),
               "Error missing 'shortMessage' field: #{inspect(error)}"

        assert Map.has_key?(error, "vars"), "Error missing 'vars' field: #{inspect(error)}"
        assert Map.has_key?(error, "fields"), "Error missing 'fields' field: #{inspect(error)}"
        assert Map.has_key?(error, "path"), "Error missing 'path' field: #{inspect(error)}"

        # Type assertions
        assert is_binary(error["type"]), "Error type should be string: #{inspect(error)}"

        assert is_binary(error["message"]),
               "Error message should be string: #{inspect(error)}"

        assert is_binary(error["shortMessage"]),
               "Error shortMessage should be string: #{inspect(error)}"

        assert is_map(error["vars"]), "Error vars should be map: #{inspect(error)}"
        assert is_list(error["fields"]), "Error fields should be list: #{inspect(error)}"
        assert is_list(error["path"]), "Error path should be list: #{inspect(error)}"
      end
    end
  end

  describe "error paths" do
    test "an error on an array item carries its index as an integer path segment" do
      conn = TestHelpers.build_rpc_conn()

      result =
        AshRpc.validate_action(AshTypescript.RpcProfile, conn, %{
          "action" => "create_todo",
          "input" => %{
            "title" => "Indexed",
            "userId" => Ash.UUID.generate(),
            "metadataHistory" => [
              %{"category" => "ok"},
              %{"category" => "bad", "priorityScore" => 500}
            ]
          }
        })

      assert result["success"] == false
      paths = Enum.map(result["errors"], & &1["path"])

      assert ["metadataHistory", 1] in paths
    end
  end
end
