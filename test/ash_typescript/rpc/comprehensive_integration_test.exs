# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.ComprehensiveIntegrationTest do
  @moduledoc """
  A create, get, update and list smoke test of the AshRpc runtime through
  `AshTypescript.RpcProfile` and the test manifest, over the fixtures'
  custom types (`colorPalette`, `priorityScore`) and typed struct
  (`statistics`). ash_rpc's own suite tests the runtime behaviour itself.
  """

  use ExUnit.Case, async: false
  alias AshTypescript.Test.TestHelpers

  @moduletag :ash_typescript

  describe "basic CRUD operations with precise assertions" do
    test "create_todo -> get_todo -> list_todos complete workflow" do
      conn = TestHelpers.build_rpc_conn()

      # Step 1: Create a user first (required for todo relationship)
      user_params = %{
        "action" => "create_user",
        "input" => %{
          "name" => "John Doe",
          "email" => "john@example.com"
        },
        "fields" => ["id", "name", "email"]
      }

      user_result = AshRpc.run_action(AshTypescript.RpcProfile, conn, user_params)
      assert user_result["success"] == true
      assert Map.has_key?(user_result["data"], "id")
      assert user_result["data"]["name"] == "John Doe"
      assert user_result["data"]["email"] == "john@example.com"

      user_id = user_result["data"]["id"]

      # Step 2: Create a todo with comprehensive field data
      todo_params = %{
        "action" => "create_todo",
        "input" => %{
          "title" => "Test Todo",
          "description" => "A comprehensive test todo",
          "priority" => "high",
          "status" => "pending",
          "dueDate" => "2024-12-31",
          "tags" => ["urgent", "testing"],
          "userId" => user_id,
          "metadata" => %{
            "category" => "work",
            "priorityScore" => 85
          },
          "priorityScore" => 85,
          "colorPalette" => %{
            "primary" => "#FF5733",
            "secondary" => "#33FF57",
            "accent" => "#3357FF"
          },
          "timestampInfo" => %{
            "createdBy" => "test-user",
            "createdAt" => "2024-01-15T10:00:00Z",
            "updatedBy" => "test-user",
            "updatedAt" => "2024-01-14T18:00:00Z"
          },
          "statistics" => %{
            "viewCount" => 0,
            "editCount" => 1,
            "completionTimeSeconds" => 3600,
            "difficultyRating" => 3.5,
            "performanceMetrics" => %{
              "focusTimeSeconds" => 2400,
              "interruptionCount" => 2,
              "efficiencyScore" => 0.85,
              "taskComplexity" => "medium"
            }
          }
        },
        "fields" => [
          "id",
          "title",
          "description",
          "status",
          "priority",
          "dueDate",
          "tags",
          "createdAt",
          %{"metadata" => ["category", "priorityScore"]},
          "priorityScore",
          %{"colorPalette" => ["primary", "secondary", "accent"]},
          %{"timestampInfo" => ["createdBy", "createdAt", "updatedBy", "updatedAt"]},
          %{
            "statistics" => [
              "viewCount",
              "editCount",
              "completionTimeSeconds",
              "difficultyRating",
              "performanceMetrics"
            ]
          }
        ]
      }

      create_result = AshRpc.run_action(AshTypescript.RpcProfile, conn, todo_params)
      assert create_result["success"] == true

      # Assert all created fields are returned correctly
      todo_data = create_result["data"]
      assert Map.has_key?(todo_data, "id")
      assert todo_data["title"] == "Test Todo"
      assert todo_data["description"] == "A comprehensive test todo"
      assert todo_data["status"] == "pending"
      assert todo_data["priority"] == "high"
      assert todo_data["dueDate"] == "2024-12-31"
      assert todo_data["tags"] == ["urgent", "testing"]
      assert Map.has_key?(todo_data, "createdAt")

      # Assert embedded resource data
      assert todo_data["metadata"]["category"] == "work"
      assert todo_data["metadata"]["priorityScore"] == 85

      # Assert custom type data (a custom type with declared fields is a typed map)
      assert todo_data["priorityScore"] == 85
      assert todo_data["colorPalette"]["primary"] == "#FF5733"
      assert todo_data["colorPalette"]["secondary"] == "#33FF57"
      assert todo_data["colorPalette"]["accent"] == "#3357FF"

      # Assert TypedStruct data
      assert todo_data["timestampInfo"]["createdBy"] == "test-user"
      assert todo_data["timestampInfo"]["createdAt"] == "2024-01-15T10:00:00Z"
      assert todo_data["timestampInfo"]["updatedBy"] == "test-user"
      assert todo_data["timestampInfo"]["updatedAt"] == "2024-01-14T18:00:00Z"
      assert todo_data["statistics"]["viewCount"] == 0
      assert todo_data["statistics"]["editCount"] == 1
      assert todo_data["statistics"]["completionTimeSeconds"] == 3600
      assert todo_data["statistics"]["difficultyRating"] == 3.5
      assert todo_data["statistics"]["performanceMetrics"]["focusTimeSeconds"] == 2400
      assert todo_data["statistics"]["performanceMetrics"]["interruptionCount"] == 2
      assert todo_data["statistics"]["performanceMetrics"]["efficiencyScore"] == 0.85
      assert todo_data["statistics"]["performanceMetrics"]["taskComplexity"] == "medium"

      todo_id = todo_data["id"]

      # Step 3: Get the todo with relationship and calculation fields
      get_params = %{
        "action" => "get_todo",
        "input" => %{"id" => todo_id},
        "fields" => [
          "id",
          "title",
          "description",
          "status",
          "priority",
          "dueDate",
          # Simple calculations
          "isOverdue",
          "daysUntilDue",
          # Relationship
          %{"user" => ["id", "name", "email"]},
          # Embedded resources
          %{"metadata" => ["category", "priorityScore"]},
          # Custom types (no field selection)
          "priorityScore",
          # TypedStruct fields (require field selection)
          %{"timestampInfo" => ["createdBy", "createdAt", "updatedBy", "updatedAt"]}
        ]
      }

      get_result = AshRpc.run_action(AshTypescript.RpcProfile, conn, get_params)
      assert get_result["success"] == true

      get_data = get_result["data"]
      assert get_data["id"] == todo_id
      assert get_data["title"] == "Test Todo"
      assert get_data["description"] == "A comprehensive test todo"
      assert get_data["status"] == "pending"
      assert get_data["priority"] == "high"
      assert get_data["dueDate"] == "2024-12-31"

      # Assert calculations are computed
      assert is_boolean(get_data["isOverdue"])
      assert is_integer(get_data["daysUntilDue"])

      # Assert relationship data is loaded
      assert get_data["user"]["id"] == user_id
      assert get_data["user"]["name"] == "John Doe"
      assert get_data["user"]["email"] == "john@example.com"

      # Assert embedded resources are preserved
      assert get_data["metadata"]["category"] == "work"
      assert get_data["metadata"]["priorityScore"] == 85
      assert get_data["priorityScore"] == 85

      # Step 4: List todos with filtering and field selection
      list_params = %{
        "action" => "list_todos",
        "input" => %{
          "priorityFilter" => "high"
        },
        "fields" => [
          "id",
          "title",
          "status",
          "priority",
          "createdAt",
          %{"user" => ["id", "name"]}
        ],
        "page" => %{"limit" => 10, "offset" => 0}
      }

      list_result = AshRpc.run_action(AshTypescript.RpcProfile, conn, list_params)
      assert list_result["success"] == true
      assert is_list(list_result["data"]["results"])
      assert length(list_result["data"]["results"]) == 1

      listed_todo = List.first(list_result["data"]["results"])
      assert listed_todo["id"] == todo_id
      assert listed_todo["title"] == "Test Todo"
      assert listed_todo["status"] == "pending"
      assert listed_todo["priority"] == "high"
      assert Map.has_key?(listed_todo, "createdAt")
      assert listed_todo["user"]["id"] == user_id
      assert listed_todo["user"]["name"] == "John Doe"

      # Step 5: Update the todo
      update_params = %{
        "action" => "update_todo",
        "identity" => todo_id,
        "input" => %{
          "status" => "ongoing",
          "description" => "Updated description"
        },
        "fields" => ["id", "title", "status", "description"]
      }

      update_result = AshRpc.run_action(AshTypescript.RpcProfile, conn, update_params)
      assert update_result["success"] == true
      assert update_result["data"]["id"] == todo_id
      assert update_result["data"]["title"] == "Test Todo"
      assert update_result["data"]["status"] == "ongoing"
      assert update_result["data"]["description"] == "Updated description"
    end
  end
end
