# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.RequestedFieldsProcessorTest do
  # Field-selection cases ash_rpc's own suite does not reach yet. Every other
  # processor test moved to ash_rpc (field_selector_test.exs and the
  # per-feature files); these stay until ash_rpc has an equivalent.
  use ExUnit.Case
  import AshTypescript.Test.TestHelpers, only: [rpc_runtime: 0]
  alias AshRpc.RequestedFieldsProcessor

  describe "a calculation with arguments that returns a resource" do
    test "processes calculation with nested relationship field selection" do
      {:ok, {select, load, extraction_template}} =
        RequestedFieldsProcessor.process(rpc_runtime(), AshTypescript.Test.Todo, :read, [
          :id,
          %{
            self: %{
              args: %{prefix: "test"},
              fields: [
                :title,
                :description,
                %{user: [:id, :name]}
              ]
            }
          }
        ])

      assert select == [:id]

      assert load == [
               {:self, {%{prefix: "test"}, [:title, :description, {:user, [:id, :name]}]}}
             ]

      assert extraction_template == [:id, self: [:title, :description, user: [:id, :name]]]
    end

    test "processes calculation with complex nested relationships" do
      {:ok, {select, load, extraction_template}} =
        RequestedFieldsProcessor.process(rpc_runtime(), AshTypescript.Test.Todo, :read, [
          %{
            self: %{
              args: %{prefix: "complex"},
              fields: [
                :id,
                :title,
                %{
                  user: [
                    :id,
                    :name,
                    %{comments: [:id, :content]}
                  ]
                }
              ]
            }
          }
        ])

      assert select == []

      assert load == [
               {:self,
                {%{prefix: "complex"},
                 [:id, :title, {:user, [:id, :name, {:comments, [:id, :content]}]}]}}
             ]

      assert extraction_template == [
               self: [:id, :title, user: [:id, :name, comments: [:id, :content]]]
             ]
    end

    test "processes calculation selecting only relationships" do
      {:ok, {select, load, extraction_template}} =
        RequestedFieldsProcessor.process(rpc_runtime(), AshTypescript.Test.Todo, :read, [
          %{
            self: %{
              args: %{prefix: "test"},
              fields: [%{user: [:id, :name]}]
            }
          }
        ])

      assert select == []
      assert load == [{:self, {%{prefix: "test"}, [{:user, [:id, :name]}]}}]
      assert extraction_template == [self: [user: [:id, :name]]]
    end

    test "processes calculation selecting only other calculations" do
      {:ok, {select, load, extraction_template}} =
        RequestedFieldsProcessor.process(rpc_runtime(), AshTypescript.Test.Todo, :read, [
          %{
            self: %{
              args: %{prefix: "test"},
              fields: [:is_overdue, :days_until_due]
            }
          }
        ])

      assert select == []
      assert load == [{:self, {%{prefix: "test"}, [:is_overdue, :days_until_due]}}]
      assert extraction_template == [self: [:is_overdue, :days_until_due]]
    end
  end

  describe "union members" do
    test "processes mixed simple and complex union members in single map" do
      {:ok, {select, load, extraction_template}} =
        RequestedFieldsProcessor.process(rpc_runtime(), AshTypescript.Test.Todo, :read, [
          :id,
          %{
            content: [
              :note,
              %{
                text: [:id, :text, :formatting, :display_text],
                checklist: [:id, :title, :total_items]
              }
            ]
          }
        ])

      assert select == [:id, :content]
      assert load == [{:content, [{:text, [:display_text]}, {:checklist, [:total_items]}]}]

      assert [:id, {:content, content_fields}] = extraction_template
      assert :note in content_fields
      assert {:text, [:id, :text, :formatting, :display_text]} in content_fields
      assert {:checklist, [:id, :title, :total_items]} in content_fields
    end
  end

  describe "generic action returns" do
    test "an unknown key given a nested selection on a typed-map return is unknown_field" do
      {:error, error} =
        RequestedFieldsProcessor.process(
          rpc_runtime(),
          AshTypescript.Test.Todo,
          :get_statistics,
          [
            %{nested: [:field]}
          ]
        )

      assert error == {:unknown_field, :nested, "map", []}
    end

    test "requires field selection for array of typed struct return types" do
      {:error, error} =
        RequestedFieldsProcessor.process(
          rpc_runtime(),
          AshTypescript.Test.Task,
          :list_task_stats,
          []
        )

      assert error == {:requires_field_selection, :field_constrained_type, []}
    end
  end

  describe "an empty selection" do
    test "on a resource read gives an empty select, load and template" do
      {:ok, {select, load, extraction_template}} =
        RequestedFieldsProcessor.process(rpc_runtime(), AshTypescript.Test.Todo, :read, [])

      assert select == []
      assert load == []
      assert extraction_template == []
    end
  end
end
