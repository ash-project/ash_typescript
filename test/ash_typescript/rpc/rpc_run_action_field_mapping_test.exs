# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.RpcRunActionFieldMappingTest do
  # One round trip with Task's argument_names input (completed? -> isCompleted)
  # and field_names output (archived? -> isArchived). The names themselves are
  # checked on the decoration in rpc_mapping_source_test.exs.
  use ExUnit.Case, async: true
  alias AshTypescript.Test.Task

  setup do
    conn = %Plug.Conn{
      assigns: %{
        ash_actor: nil,
        ash_tenant: nil
      }
    }

    {:ok, conn: conn}
  end

  describe "combined field and argument mapping" do
    test "update action with both mapped input and output", %{conn: conn} do
      # Create a task with archived? set to true
      task =
        Task
        |> Ash.Changeset.for_create(:create, %{title: "Combined Test"})
        |> Ash.Changeset.force_change_attribute(:archived?, true)
        |> Ash.create!()

      # Update using mapped argument name and request mapped field names
      result =
        AshRpc.run_action(AshTypescript.RpcProfile, conn, %{
          "action" => "mark_completed_task",
          "resource" => "Task",
          "identity" => task.id,
          "input" => %{
            # Mapped argument name
            "isCompleted" => true
          },
          # Mapped field name in output
          "fields" => ["id", "title", "completed", "isArchived"]
        })

      assert %{"success" => true, "data" => updated_task} = result
      assert updated_task["title"] == "Combined Test"
      assert updated_task["completed"] == true
      assert updated_task["isArchived"] == true
      # Verify original names are not present
      refute Map.has_key?(updated_task, "archived?")
    end
  end
end
