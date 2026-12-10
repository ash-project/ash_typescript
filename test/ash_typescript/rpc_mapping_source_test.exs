# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.RpcMappingSourceTest do
  use ExUnit.Case, async: true

  alias AshRpc.Manifest.Custom
  alias AshTypescript.Test.{GeoPoint, InputParsing, Task, User}

  setup_all do
    %{manifest: AshTypescript.manifest()}
  end

  test "the configured manifest carries custom.ash_rpc from RpcMappingSource", %{manifest: m} do
    assert AshRpc.Manifest.mapping_source(m) == AshTypescript.RpcMappingSource
    assert AshRpc.Manifest.output_formatter(m) == :camel_case
  end

  test "wire entrypoints mirror rpc_action DSL", %{manifest: m} do
    e = AshRpc.Manifest.entrypoint_lookup(m)["list_todos"]

    assert %AshRpc.Entrypoint{
             resource: AshTypescript.Test.Todo,
             domain: AshTypescript.Test.Domain
           } =
             e

    assert is_boolean(e.not_found_error?)
  end

  test "typed queries are not on the wire", %{manifest: m} do
    names = AshTypescript.typed_query_lookup() |> Map.keys()
    assert names != []
    assert Enum.all?(names, &(not Map.has_key?(AshRpc.Manifest.entrypoint_lookup(m), &1)))
  end

  test "resources without AshTypescript.Resource are not exposed", %{manifest: m} do
    assert %Ash.Info.Manifest.Resource{} =
             not_exposed = AshRpc.Manifest.resource_lookup(m)[AshTypescript.Test.NotExposed]

    refute Custom.exposed?(not_exposed)
  end

  describe "client names in custom.ash_rpc" do
    test "argument_names become the wire input keys of their actions", %{manifest: m} do
      actions = AshRpc.Manifest.action_lookup(m)
      keys = &Custom.action_expected_input_keys(actions[&1])

      assert keys.({InputParsing.Resource, :search}) == %{
               "query" => :query,
               "includeDeleted" => :include_deleted?,
               "filterBy1" => :filter_by_1?
             }

      assert Map.take(keys.({InputParsing.Resource, :create_with_args}), [
               "isUrgent",
               "priority1"
             ]) == %{"isUrgent" => :is_urgent?, "priority1" => :priority_1}

      assert Map.take(keys.({Task, :mark_completed}), ["isCompleted"]) ==
               %{"isCompleted" => :is_task_completed_now?}

      # The argument shares the attribute's name; its entry wins over the field's "isActive".
      assert keys.({User, :read_with_invalid_arg}) == %{"onlyActive" => :is_active?}
    end

    test "field_names of Task and User, next to formatter-made names", %{manifest: m} do
      resources = AshRpc.Manifest.resource_lookup(m)

      assert Map.take(Custom.field_names(resources[Task]), [
               :archived?,
               :owner_1,
               :owner_1_id,
               :title
             ]) == %{
               archived?: "isArchived",
               owner_1: "owner",
               owner_1_id: "ownerId",
               title: "title"
             }

      assert Map.take(Custom.field_names(resources[User]), [:address_line_1, :is_active?, :name]) ==
               %{address_line_1: "addressLine1", is_active?: "isActive", name: "name"}
    end

    test "typescript_field_names/0 of the input-parsing NewTypes", %{manifest: m} do
      types = AshRpc.Manifest.type_lookup(m)

      expected = %{
        InputParsing.Stats => %{
          total_count_1: "totalCount1",
          is_complete?: "isComplete",
          last_updated_at: "lastUpdatedAt"
        },
        InputParsing.InputDataMap => %{item_name: "itemName", is_valid?: "isValid"},
        InputParsing.Options => %{cache_enabled_1?: "cacheEnabled1", retry_limit: "retryLimit"},
        InputParsing.LocationTuple => %{lat_1: "lat1", lng_1: "lng1", is_verified?: "isVerified"},
        InputParsing.PreferencesKeyword => %{
          theme_1: "theme1",
          font_size: "fontSize",
          is_dark_mode?: "isDarkMode"
        },
        InputParsing.DeepNestedSettings => %{
          display_name: "displayName",
          is_enabled_1?: "isEnabled1",
          inner_config: "innerConfig"
        },
        InputParsing.InnerConfig => %{
          max_retries_1: "maxRetries1",
          is_cached?: "isCached",
          timeout_ms: "timeoutMs"
        },
        InputParsing.DataContentMap => %{item_count: "itemCount", is_cached?: "isCached"}
      }

      assert Map.new(expected, fn {type, _} -> {type, Custom.type_field_names(types[type])} end) ==
               expected
    end

    test "typescript_field_names/0 of TypedStructs", %{manifest: m} do
      types = AshRpc.Manifest.type_lookup(m)

      assert Map.take(Custom.type_field_names(types[AshTypescript.Test.TodoStatistics]), [
               :all_completed?,
               :view_count
             ]) == %{all_completed?: "allCompleted", view_count: "viewCount"}

      assert Map.take(Custom.type_field_names(types[AshTypescript.Test.TaskStats]), [
               :completed?,
               :is_urgent?
             ]) == %{completed?: "completed", is_urgent?: "isUrgent"}
    end

    test "metadata_field_names become the entrypoint's client metadata names", %{manifest: m} do
      entrypoints = AshRpc.Manifest.entrypoint_lookup(m)

      assert entrypoints["read_tasks_with_mapped_metadata"].client_metadata_field_names == %{
               "meta1" => :meta_1,
               "isValid" => :is_valid?,
               "field2" => :field_2
             }

      assert entrypoints["create_task_with_snake_mapped_metadata"].client_metadata_field_names ==
               %{"some_string_value" => :some_string}
    end
  end

  describe "rpc_action options on the wire entrypoint" do
    test "enable_filter?, enable_sort? and read_action", %{manifest: m} do
      entrypoints = AshRpc.Manifest.entrypoint_lookup(m)
      options = &Map.take(entrypoints[&1], [:enable_filter?, :enable_sort?, :read_action])

      assert options.("list_todos") ==
               %{enable_filter?: true, enable_sort?: true, read_action: nil}

      assert options.("list_todos_no_filter") ==
               %{enable_filter?: false, enable_sort?: true, read_action: nil}

      assert options.("list_todos_no_sort") ==
               %{enable_filter?: true, enable_sort?: false, read_action: nil}

      assert options.("list_todos_no_filter_no_sort") ==
               %{enable_filter?: false, enable_sort?: false, read_action: nil}

      assert options.("update_todo_scoped") ==
               %{enable_filter?: true, enable_sort?: true, read_action: :read_incomplete}
    end

    test "get?, not_found_error? and identities", %{manifest: m} do
      entrypoints = AshRpc.Manifest.entrypoint_lookup(m)
      options = &Map.take(entrypoints[&1], [:get?, :not_found_error?, :identities])

      assert options.("get_single_todo_nullable") ==
               %{get?: true, not_found_error?: false, identities: [:_primary_key]}

      for name <- ["update_me", "destroy_me"],
          do: assert(entrypoints[name].identities == [], name)

      assert entrypoints["update_user_by_identity"].identities == [:_primary_key, :unique_email]
      assert entrypoints["update_user_by_email"].identities == [:unique_email]
    end

    test "show_metadata nil, false, [] and a list become exposed_metadata_fields", %{manifest: m} do
      entrypoints = AshRpc.Manifest.entrypoint_lookup(m)

      expected = %{
        "all" => [:some_string, :some_number, :some_boolean],
        "false" => [],
        "empty" => [],
        "one" => [:some_string],
        "two" => [:some_string, :some_number]
      }

      for prefix <- ~w(read_tasks_with_metadata create_task_metadata update_task_metadata
                       destroy_task_metadata),
          {suffix, fields} <- expected do
        name = "#{prefix}_#{suffix}"
        assert entrypoints[name].exposed_metadata_fields == fields, name
      end

      # Unset is the same as nil.
      assert entrypoints["read_tasks_with_metadata"].exposed_metadata_fields ==
               expected["all"]
    end
  end

  describe "AshTypescript.Manifest.redecorate/2" do
    setup %{manifest: m} do
      %{pascal: AshTypescript.Manifest.redecorate(m, output_formatter: :pascal_case)}
    end

    test "keeps the explicit client names and reformats the rest", %{pascal: p} do
      resources = AshRpc.Manifest.resource_lookup(p)
      actions = AshRpc.Manifest.action_lookup(p)
      types = AshRpc.Manifest.type_lookup(p)
      entrypoints = AshRpc.Manifest.entrypoint_lookup(p)

      assert AshRpc.Manifest.output_formatter(p) == :pascal_case

      assert Map.take(Custom.field_names(resources[User]), [:address_line_1, :is_active?, :name]) ==
               %{address_line_1: "addressLine1", is_active?: "isActive", name: "Name"}

      assert Custom.action_expected_input_keys(actions[{InputParsing.Resource, :search}]) == %{
               "Query" => :query,
               "includeDeleted" => :include_deleted?,
               "filterBy1" => :filter_by_1?
             }

      assert Custom.custom_type?(types[GeoPoint])

      assert Custom.type_field_names(types[GeoPoint]) == %{
               lat: "Lat",
               lng: "Lng"
             }

      assert Custom.type_field_names(types[InputParsing.Stats]) == %{
               total_count_1: "totalCount1",
               is_complete?: "isComplete",
               last_updated_at: "LastUpdatedAt"
             }

      assert entrypoints["read_tasks_with_mapped_metadata"].client_metadata_field_names == %{
               "meta1" => :meta_1,
               "isValid" => :is_valid?,
               "field2" => :field_2
             }
    end
  end
end
