# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.MappedNamesRoundTripTest do
  @moduledoc """
  Requests over the wire whose keys are ash_typescript's mapped client names:
  `field_names` on output, `argument_names` on input, and an explicit
  `field_names` entry under another output formatter (`redecorate/2`). The
  names themselves are checked on the decoration in
  `rpc_mapping_source_test.exs`; ash_rpc's `field_name_translation_test.exs`
  tests the translation.
  """
  use ExUnit.Case, async: true

  alias AshTypescript.Test.{Task, TestHelpers, User}

  describe "a read with User's argument_names input and field_names output" do
    setup do
      %{conn: %Plug.Conn{assigns: %{ash_actor: nil, ash_tenant: "test_tenant"}}}
    end

    test "the mapped argument filters and the mapped field is returned", %{conn: conn} do
      User
      |> Ash.Changeset.for_create(:create, %{
        name: "Charlie Brown",
        email: "charlie@example.com",
        address_line_1: "987 Birch Lane"
      })
      |> Ash.create!(tenant: "test_tenant")

      result =
        AshRpc.run_action(AshTypescript.RpcProfile, conn, %{
          "action" => "read_with_invalid_arg",
          "input" => %{"onlyActive" => true},
          "fields" => ["id", "name", "email", "addressLine1"]
        })

      assert %{"success" => true, "data" => users} = result

      charlie = Enum.find(users, &(&1["name"] == "Charlie Brown"))
      assert charlie["addressLine1"] == "987 Birch Lane"
      refute Map.has_key?(charlie, "address_line_1")
    end
  end

  describe "an update with Task's argument_names input and field_names output" do
    setup do
      %{conn: %Plug.Conn{assigns: %{ash_actor: nil, ash_tenant: nil}}}
    end

    test "completed? is sent as isCompleted and archived? returned as isArchived",
         %{conn: conn} do
      task =
        Task
        |> Ash.Changeset.for_create(:create, %{title: "Combined Test"})
        |> Ash.Changeset.force_change_attribute(:archived?, true)
        |> Ash.create!()

      result =
        AshRpc.run_action(AshTypescript.RpcProfile, conn, %{
          "action" => "mark_completed_task",
          "identity" => task.id,
          "input" => %{"isCompleted" => true},
          "fields" => ["id", "title", "completed", "isArchived"]
        })

      assert %{"success" => true, "data" => updated_task} = result
      assert updated_task["title"] == "Combined Test"
      assert updated_task["completed"] == true
      assert updated_task["isArchived"] == true
      refute Map.has_key?(updated_task, "archived?")
    end
  end

  describe "an explicit field_names entry under the pascal_case formatter" do
    setup do
      conn = TestHelpers.build_rpc_conn()

      %{"success" => true} =
        AshRpc.run_action(AshTypescript.RpcProfile, conn, %{
          "action" => "create_user",
          "input" => %{"name" => "John Doe", "email" => "john@example.com"},
          "fields" => ["id"]
        })

      pascal =
        AshTypescript.Manifest.redecorate(AshTypescript.manifest(),
          output_formatter: :pascal_case
        )

      %{conn: conn, pascal: pascal}
    end

    # address_line_1: "addressLine1" stays the client name; every other key,
    # the top-level request keys included, follows the formatter.
    test "keeps its name while the other keys are PascalCase", %{conn: conn, pascal: pascal} do
      result =
        AshRpc.run_action(
          AshTypescript.RpcProfile,
          conn,
          %{"Action" => "list_users", "Fields" => ["Id", "Name", "Email", "addressLine1"]},
          manifest: pascal
        )

      assert result["Success"] == true
      assert [_ | _] = result["Data"]

      for user <- result["Data"] do
        assert Map.keys(user) |> Enum.sort() == ["Email", "Id", "Name", "addressLine1"]
      end
    end
  end
end
