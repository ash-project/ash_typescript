# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Test.Task do
  @moduledoc """
  Test resource for validating field and argument name mapping in RPC actions.

  This resource demonstrates:
  - Attribute names that are invalid TypeScript identifiers (`:archived?`)
  - Argument names that are invalid TypeScript identifiers (`:completed?`)
  - Mapping these to valid TypeScript names via DSL options
  """

  use Ash.Resource,
    domain: AshTypescript.Test.Domain,
    data_layer: Ash.DataLayer.Ets,
    extensions: [AshTypescript.Resource]

  ets do
    private? true
  end

  typescript do
    type_name "Task"
    field_names archived?: "isArchived", owner_1: "owner", owner_1_id: "ownerId"
    argument_names mark_completed: [is_task_completed_now?: "isCompleted"]
  end

  attributes do
    uuid_primary_key :id

    attribute :title, :string do
      allow_nil? false
      public? true
    end

    attribute :completed, :boolean do
      allow_nil? false
      default false
      public? true
    end

    attribute :archived?, :boolean do
      allow_nil? false
      default false
      public? true
    end

    attribute :metadata, AshTypescript.Test.TaskMetadata do
      allow_nil? true
      public? true
    end

    attribute :stats, AshTypescript.Test.TaskStats do
      allow_nil? true
      public? true
    end

    attribute :custom_id, AshTypescript.Test.CustomIdentifier do
      allow_nil? true
      public? true
    end

    attribute :geo_point, AshTypescript.Test.GeoPoint do
      allow_nil? true
      public? true
    end

    attribute :position, AshTypescript.Test.CompositePoint do
      allow_nil? true
      public? true
    end

    attribute :price, AshMoney.Types.Money do
      allow_nil? true
      public? true
    end

    # A declared custom type as an array item and as a union member.
    attribute :prices, {:array, AshMoney.Types.Money} do
      allow_nil? true
      public? true
    end

    attribute :price_or_label, :union do
      allow_nil? true
      public? true

      constraints types: [
                    money: [type: AshMoney.Types.Money],
                    label: [type: :string]
                  ]
    end

    # Scalar members with their own TypeScript mapping, in a declared custom
    # type and in a NewType over :map with fields.
    attribute :theme, AshTypescript.Test.Theme do
      allow_nil? true
      public? true
    end

    attribute :theme_map, AshTypescript.Test.ThemeMap do
      allow_nil? true
      public? true
    end

    timestamps()
  end

  # A declared custom type as a calculation argument.
  calculations do
    calculate :theme_label, :string, expr("themed") do
      argument :theme, AshTypescript.Test.Theme, allow_nil?: false
      public? true
    end
  end

  relationships do
    # Renamed for the client (owner_1 -> "owner"), so filter keys must use the override
    belongs_to :owner_1, AshTypescript.Test.User, public?: true
  end

  actions do
    defaults [:read]

    read :read_with_metadata do
      metadata :some_string, :string, allow_nil?: false, default: "default_value"
      metadata :some_number, :integer, allow_nil?: false, default: 123
      metadata :some_boolean, :boolean

      prepare fn query, _context ->
        Ash.Query.after_action(query, fn _query, results ->
          # Set metadata on each result
          results_with_metadata =
            Enum.map(results, fn record ->
              record
              |> Ash.Resource.put_metadata(:some_string, "default_value")
              |> Ash.Resource.put_metadata(:some_number, 123)
              |> Ash.Resource.put_metadata(:title, 1)
            end)

          {:ok, results_with_metadata}
        end)
      end
    end

    # Paginated reads with metadata: each pagination kind, optional and required
    # (the optional offset and mixed ones not countable).
    read :read_metadata_offset do
      metadata :some_string, :string
      pagination offset?: true, required?: false, countable: false
    end

    read :read_metadata_offset_required do
      metadata :some_string, :string
      pagination offset?: true, required?: true, default_limit: 10
    end

    read :read_metadata_keyset do
      metadata :some_string, :string
      pagination keyset?: true, required?: false
    end

    read :read_metadata_keyset_required do
      metadata :some_string, :string
      pagination keyset?: true, required?: true, default_limit: 10
    end

    read :read_metadata_mixed do
      metadata :some_string, :string
      pagination offset?: true, keyset?: true, required?: false, countable: false
    end

    read :read_metadata_mixed_required do
      metadata :some_string, :string
      pagination offset?: true, keyset?: true, required?: true, default_limit: 10
    end

    read :read_with_typed_map_metadata do
      metadata :audit_entries, {:array, :map},
        constraints: [
          items: [
            fields: [
              field_name: [type: :string],
              old_value: [type: :string]
            ]
          ]
        ]

      metadata :completion_info, :map,
        constraints: [
          fields: [
            completed_at: [type: :string],
            completed_by: [type: :string]
          ]
        ]

      # A declared custom type as action metadata.
      metadata :total, AshMoney.Types.Money

      prepare fn query, _context ->
        Ash.Query.after_action(query, fn _query, results ->
          results_with_metadata =
            Enum.map(results, fn record ->
              record
              |> Ash.Resource.put_metadata(:audit_entries, [
                %{field_name: "title", old_value: "Old Title"},
                %{field_name: "completed", old_value: "false"}
              ])
              |> Ash.Resource.put_metadata(:completion_info, %{
                completed_at: "2025-01-15T10:30:00Z",
                completed_by: "user_123"
              })
            end)

          {:ok, results_with_metadata}
        end)
      end
    end

    # Metadata of a resource, a union and a recursive resource.
    read :read_with_rich_metadata do
      metadata :assignee, :struct,
        constraints: [instance_of: AshTypescript.Test.NoRelationshipsResource]

      metadata :outcome, :union,
        constraints: [types: [done: [type: :boolean], reason: [type: :string]]]

      metadata :node, :struct, constraints: [instance_of: AshTypescript.Test.TaskNode]

      prepare fn query, _context ->
        Ash.Query.after_action(query, fn _query, results ->
          {:ok,
           Enum.map(results, fn record ->
             record
             |> Ash.Resource.put_metadata(:assignee, %AshTypescript.Test.NoRelationshipsResource{
               id: "6f4f4bd6-4a50-4f35-9f63-d5b0f3c6f1a1",
               name: "Owner"
             })
             |> Ash.Resource.put_metadata(:outcome, %Ash.Union{type: :reason, value: "blocked"})
             |> Ash.Resource.put_metadata(:node, %AshTypescript.Test.TaskNode{
               id: "0b6d3b34-3f8e-4d4f-8d5b-1f2a3c4d5e6f",
               label: "Child",
               parent: %AshTypescript.Test.TaskNode{
                 id: "9a7f2c1e-5b6d-4e8f-a1b2-c3d4e5f60718",
                 label: "Root",
                 parent: nil
               }
             })
           end)}
        end)
      end
    end

    read :read_with_unconstrained_map_metadata do
      metadata :raw_audit, :map
      metadata :raw_events, {:array, :map}

      prepare fn query, _context ->
        Ash.Query.after_action(query, fn _query, results ->
          results_with_metadata =
            Enum.map(results, fn record ->
              record
              |> Ash.Resource.put_metadata(:raw_audit, %{
                "_id" => "audit-1",
                "_type" => "audit.event",
                "_createdAt" => "2026-04-14T00:00:00Z",
                "nested" => %{"_rev" => "rev-1", "field_name" => "title"}
              })
              |> Ash.Resource.put_metadata(:raw_events, [
                %{"_id" => "evt-1", "event_type" => "created"},
                %{"_id" => "evt-2", "event_type" => "updated"}
              ])
            end)

          {:ok, results_with_metadata}
        end)
      end
    end

    read :read_with_invalid_metadata_names do
      metadata :meta_1, :string, allow_nil?: false, default: "metadata_value"
      metadata :is_valid?, :boolean, allow_nil?: false, default: true
      metadata :field_2, :integer, allow_nil?: false, default: 999

      prepare fn query, _context ->
        Ash.Query.after_action(query, fn _query, results ->
          # Set metadata on each result
          results_with_metadata =
            Enum.map(results, fn record ->
              record
              |> Ash.Resource.put_metadata(:meta_1, "metadata_value")
              |> Ash.Resource.put_metadata(:is_valid?, true)
              |> Ash.Resource.put_metadata(:field_2, 999)
            end)

          {:ok, results_with_metadata}
        end)
      end
    end

    create :create do
      accept [:title, :price, :custom_id, :geo_point, :position, :theme, :theme_map]
      primary? true
      metadata :some_string, :string, allow_nil?: false
      metadata :some_number, :integer, allow_nil?: false
      metadata :some_boolean, :boolean

      change fn changeset, _context ->
        Ash.Changeset.after_action(changeset, fn _changeset, record ->
          {:ok,
           record
           |> Ash.Resource.put_metadata(:some_string, "created")
           |> Ash.Resource.put_metadata(:some_number, 456)
           |> Ash.Resource.put_metadata(:some_boolean, false)}
        end)
      end
    end

    create :create_with_unconstrained_map_metadata do
      accept [:title]
      metadata :raw_result, :map

      change fn changeset, _context ->
        Ash.Changeset.after_action(changeset, fn _changeset, record ->
          {:ok,
           Ash.Resource.put_metadata(record, :raw_result, %{
             "_id" => "doc-42",
             "_type" => "task",
             "_createdAt" => "2026-04-14T12:00:00Z"
           })}
        end)
      end
    end

    update :update do
      accept [:title, :archived?, :stats]
      primary? true
      require_atomic? false
      metadata :some_string, :string, allow_nil?: false
      metadata :some_number, :integer, allow_nil?: false
      metadata :some_boolean, :boolean

      change fn changeset, _context ->
        Ash.Changeset.after_action(changeset, fn _changeset, record ->
          {:ok,
           record
           |> Ash.Resource.put_metadata(:some_string, "updated")
           |> Ash.Resource.put_metadata(:some_number, 789)
           |> Ash.Resource.put_metadata(:some_boolean, true)}
        end)
      end
    end

    update :mark_completed do
      require_atomic? false
      metadata :some_string, :string, allow_nil?: false
      metadata :some_number, :integer, allow_nil?: false
      metadata :some_boolean, :boolean

      argument :is_task_completed_now?, :boolean do
        allow_nil? false
      end

      change fn changeset, _context ->
        completed_value = Ash.Changeset.get_argument(changeset, :is_task_completed_now?)

        Ash.Changeset.change_attribute(changeset, :completed, completed_value)
        |> Ash.Changeset.after_action(fn _changeset, record ->
          {:ok,
           record
           |> Ash.Resource.put_metadata(:some_string, "some_value")
           |> Ash.Resource.put_metadata(:some_number, 123)
           |> Ash.Resource.put_metadata(:some_boolean, true)}
        end)
      end
    end

    destroy :destroy do
      accept [:archived?]
      primary? true
      require_atomic? false
      metadata :some_string, :string, allow_nil?: false
      metadata :some_number, :integer, allow_nil?: false
      metadata :some_boolean, :boolean

      manual fn changeset, _context ->
        # Manual destroy to ensure we can return the record with metadata
        record = changeset.data

        # Perform the actual deletion using the data layer
        with :ok <- Ash.DataLayer.destroy(changeset.resource, changeset) do
          # Create a struct with metadata to return
          record_with_metadata =
            record
            |> Ash.Resource.put_metadata(:some_string, "destroyed")
            |> Ash.Resource.put_metadata(:some_number, 999)
            |> Ash.Resource.put_metadata(:some_boolean, nil)

          {:ok, record_with_metadata}
        end
      end
    end

    action :get_task_stats, AshTypescript.Test.TaskStats do
      argument :task_id, :uuid, allow_nil?: false

      run fn input, _context ->
        # Simulate returning task statistics
        stats = %AshTypescript.Test.TaskStats{
          total_count: 10,
          completed?: true,
          is_urgent?: false,
          average_duration: 45.5
        }

        {:ok, stats}
      end
    end

    action :list_task_stats, {:array, AshTypescript.Test.TaskStats} do
      run fn _input, _context ->
        # Simulate returning multiple task statistics
        stats_list = [
          %AshTypescript.Test.TaskStats{
            total_count: 10,
            completed?: true,
            is_urgent?: false,
            average_duration: 45.5
          },
          %AshTypescript.Test.TaskStats{
            total_count: 5,
            completed?: false,
            is_urgent?: true,
            average_duration: 30.0
          }
        ]

        {:ok, stats_list}
      end
    end

    action :get_suggestion, AshTypescript.Test.Suggestion do
      argument :query, :string, allow_nil?: false

      run fn _input, _context ->
        {:ok, %{name: "Test Suggestion", category: nil, score: 85}}
      end
    end

    action :echo_line_item, AshTypescript.Test.LineItem do
      argument :line_item, AshTypescript.Test.LineItem, allow_nil?: false, public?: true

      run fn input, _context -> {:ok, input.arguments.line_item} end
    end

    action :echo_prices, {:array, AshMoney.Types.Money} do
      argument :prices, {:array, AshMoney.Types.Money}, allow_nil?: false, public?: true

      run fn input, _context -> {:ok, input.arguments.prices} end
    end

    # Recursive embedded resources (self and mutual) as inputs, and a
    # resource that holds one.
    action :accept_notes, :boolean do
      argument :note, AshTypescript.Test.TaskNote, public?: true
      argument :outline, AshTypescript.Test.TaskOutline, public?: true
      argument :board, AshTypescript.Test.TaskNoteBoard, public?: true

      run fn _input, _context -> {:ok, true} end
    end

    # A built-in aliased scalar (ULID) at an input and a result.
    action :echo_ulid, AshDoubleEntry.ULID do
      argument :ulid, AshDoubleEntry.ULID, allow_nil?: false, public?: true

      run fn input, _context -> {:ok, input.arguments.ulid} end
    end

    # A declared custom type as a union input member.
    action :describe_style, :string do
      argument :style, :union,
        allow_nil?: false,
        constraints: [
          types: [
            theme: [type: AshTypescript.Test.Theme],
            label: [type: :string]
          ]
        ]

      run fn _input, _context -> {:ok, "styled"} end
    end

    action :get_todo_ref, AshTypescript.Test.TodoRef do
      run fn _input, _context -> {:ok, %{todo: nil}} end
    end

    action :list_suggestions, {:array, AshTypescript.Test.Suggestion} do
      argument :query, :string, default: ""

      run fn _input, _context ->
        {:ok,
         [
           %{name: "Suggestion A", category: "work", score: 90},
           %{name: "Suggestion B", category: nil, score: 75}
         ]}
      end
    end
  end
end
