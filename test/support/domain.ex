# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Test.Domain do
  @moduledoc """
  Test domain for AshTypescript integration testing.

  Defines RPC actions and typed queries for test resources used in
  the AshTypescript test suite to verify TypeScript generation functionality.
  """
  use Ash.Domain,
    otp_app: :ash_typescript,
    extensions: [AshTypescript.Rpc]

  typescript_rpc do
    resource AshTypescript.Test.Todo do
      # Test namespace at action level
      rpc_action :list_todos, :read, namespace: "todos"
      rpc_action :get_todo, :get_by_id
      rpc_action :get_todo_by_id, :get_by_id

      # Test custom rpc_action description (always shown, overrides action description)
      rpc_action :list_todos_with_custom_description, :read,
        namespace: "todos",
        description: "Fetch todos with a custom public description"

      # Test deprecated option with custom message
      rpc_action :list_todos_deprecated, :read,
        namespace: "todos",
        deprecated: "Use listTodosV2 instead"

      # Test deprecated option with boolean true
      rpc_action :list_todos_deprecated_simple, :read, deprecated: true

      # Test @see tags linking to related actions
      rpc_action :list_todos_with_see, :read, see: [:create_todo, :get_todo]

      # Test get? option - retrieves single todo by primary key
      rpc_action :get_single_todo, :read, get?: true

      # Test get? with not_found_error?: false - returns null instead of error
      rpc_action :get_single_todo_nullable, :read, get?: true, not_found_error?: false

      # Test get_by with multiple fields - retrieves single todo by user_id and status
      rpc_action :get_todo_by_user_and_status, :read, get_by: [:user_id, :status]

      rpc_action :create_todo, :create
      rpc_action :update_todo, :update

      # Update scoped to a non-primary read action, used to verify that
      # validate_action honors read_action when loading the target (CVE-3201).
      rpc_action :update_todo_scoped, :update do
        read_action :read_incomplete
      end

      rpc_action :complete_todo, :complete
      rpc_action :set_priority_todo, :set_priority
      rpc_action :update_todo_with_untyped_data, :update_with_untyped_data
      rpc_action :bulk_complete_todo, :bulk_complete
      rpc_action :ping_todo, :ping
      rpc_action :get_statistics_todo, :get_statistics
      rpc_action :search_todos, :search
      rpc_action :search_paginated_todos, :search_paginated
      rpc_action :list_recent_todos, :list_recent
      rpc_action :list_high_priority_todos, :list_high_priority

      # Test enable_filter? option - disables filter support for this read action
      rpc_action :list_todos_no_filter, :read, enable_filter?: false
      # Test enable_sort? option - disables sort support for this read action
      rpc_action :list_todos_no_sort, :read, enable_sort?: false
      # Test both disabled
      rpc_action :list_todos_no_filter_no_sort, :read, enable_filter?: false, enable_sort?: false

      # Test allowed_loads - only allow loading user and comments
      rpc_action :list_todos_allow_only_user, :read, allowed_loads: [:user]
      # Test allowed_loads with nested fields
      rpc_action :list_todos_allow_nested, :read, allowed_loads: [:user, comments: [:todo]]
      # Test denied_loads - deny loading specific fields
      rpc_action :list_todos_deny_user, :read, denied_loads: [:user]
      # Test denied_loads with nested fields
      rpc_action :list_todos_deny_nested, :read, denied_loads: [comments: [:todo]]

      # Nested scalar loads (a calculation on a related resource) must be
      # checked against the restrictions too - see CVE-3210 regression test.
      rpc_action :list_todos_allow_nested_calc, :read,
        allowed_loads: [comments: [:weighted_score]]

      rpc_action :list_todos_deny_nested_calc, :read, denied_loads: [comments: [:weighted_score]]

      # Restriction on a loadable field that has a `field_names` mapping
      # (User maps is_active?: "isActive") - guards the generated Omit keys.
      rpc_action :list_todos_deny_mapped_calc, :read, denied_loads: [user: [:is_active?]]

      # Nested restriction inside a nullable array of embedded resources -
      # guards that the restricted override keeps the `| null`.
      rpc_action :list_todos_deny_history_calc, :read,
        denied_loads: [metadata_history: [:display_category]]

      rpc_action :get_keyword_options_todo, :get_keyword_options
      rpc_action :get_coordinates_info_todo, :get_coordinates_info
      rpc_action :get_custom_data_todo, :get_custom_data
      rpc_action :get_custom_data_list_todo, :get_custom_data_list
      rpc_action :get_underscored_document_todo, :get_underscored_document
      rpc_action :destroy_todo, :destroy
      rpc_action :assign_to_user_todo, :assign_to_user
      rpc_action :assign_to_users_todo, :assign_to_users

      rpc_action :process_metadata_todo, :process_metadata
      rpc_action :process_metadata_batch_todo, :process_metadata_batch

      typed_query :list_todos_user_page, :read do
        description "Pre-configured query for the user dashboard page"
        ts_fields_const_name "listTodosUserPage"
        ts_result_type_name "ListTodosUserPageResult"

        fields [
          :id,
          :title,
          :description,
          :priority,
          :comment_count,
          %{comments: [:id, :content]},
          %{self: %{args: %{prefix: "some prefix"}, fields: [:id, :title, :is_overdue]}}
        ]
      end
    end

    resource AshTypescript.Test.TodoComment do
      rpc_action :list_todo_comments, :read
      # Keyset-only, countable pagination
      rpc_action :list_todo_comments_keyset, :read_keyset_only
      rpc_action :create_todo_comment, :create
      rpc_action :update_todo_comment, :update
      rpc_action :destroy_todo_comment, :destroy
    end

    resource AshTypescript.Test.User do
      # Test namespace at action level
      rpc_action :list_users, :read, namespace: "users"
      rpc_action :read_with_invalid_arg, :read_with_invalid_arg

      # Flat restriction on a mapped calculation (is_active? -> "isActive")
      rpc_action :list_users_deny_mapped_calc, :read, denied_loads: [:is_active?]
      rpc_action :get_by_id, :get_by_id
      rpc_action :create_user, :create
      rpc_action :update_user, :update
      rpc_action :destroy_user, :destroy

      # Test get_by option - retrieves single user by email
      rpc_action :get_user_by_email, :read, get_by: [:email]

      # Test get_by with not_found_error?: false - returns null instead of error
      rpc_action :get_user_by_email_nullable, :read, get_by: [:email], not_found_error?: false

      # Test get_by with explicit not_found_error?: true (same as default)
      rpc_action :get_user_by_email_error, :read, get_by: [:email], not_found_error?: true

      # Test identities: [] for actor-scoped update/destroy actions (no identity required)
      rpc_action :update_me, :update_me, identities: []
      rpc_action :destroy_me, :destroy_me, identities: []

      # Test identities with multiple options (primary key and email identity)
      rpc_action :update_user_by_identity, :update, identities: [:_primary_key, :unique_email]

      # Test identities with only email identity (no primary key)
      rpc_action :update_user_by_email, :update, identities: [:unique_email]

      typed_query :list_users_with_invalid_arg, :read_with_invalid_arg do
        ts_fields_const_name "ListUsersWithInvalidArg"
        ts_result_type_name "ListUsersWithInvalidArgResult"
        fields [:id, :email]
      end
    end

    # Test resource-level namespace (all actions inherit this unless overridden)
    resource AshTypescript.Test.UserSettings do
      namespace("settings")

      rpc_action :list_user_settings, :read
      rpc_action :get_user_settings, :get_by_user
      rpc_action :create_user_settings, :create
      rpc_action :update_user_settings, :update
      rpc_action :destroy_user_settings, :destroy
      # Test action-level namespace override (takes precedence over resource namespace)
      rpc_action :admin_list_user_settings, :read, namespace: "admin"
    end

    resource AshTypescript.Test.Post

    resource AshTypescript.Test.OrgTodo do
      rpc_action :list_org_todos, :read
      rpc_action :get_org_todo, :get_by_id
      rpc_action :create_org_todo, :create
      rpc_action :update_org_todo, :update
      rpc_action :complete_org_todo, :complete
      rpc_action :set_priority_org_todo, :set_priority
      rpc_action :bulk_complete_org_todo, :bulk_complete
      rpc_action :validate_array_constraints_org_todo, :validate_array_constraints
      rpc_action :get_statistics_org_todo, :get_statistics
      rpc_action :search_org_todos, :search
      rpc_action :destroy_org_todo, :destroy
    end

    resource AshTypescript.Test.OrgComment do
      rpc_action :list_org_comments, :read
      rpc_action :create_org_comment, :create
    end

    resource AshTypescript.Test.Task do
      rpc_action :list_tasks, :read
      rpc_action :read_tasks_with_metadata, :read_with_metadata
      rpc_action :create_task, :create
      rpc_action :update_task, :update
      rpc_action :mark_completed_task, :mark_completed
      rpc_action :destroy_task, :destroy
      rpc_action :get_task_stats, :get_task_stats
      rpc_action :list_task_stats, :list_task_stats
      rpc_action :get_suggestion, :get_suggestion
      rpc_action :list_suggestions, :list_suggestions

      rpc_action :read_tasks_with_mapped_metadata, :read_with_invalid_metadata_names,
        show_metadata: [:meta_1, :is_valid?, :field_2],
        metadata_field_names: [meta_1: "meta1", is_valid?: "isValid", field_2: "field2"]

      rpc_action :read_tasks_with_metadata_all, :read_with_metadata, show_metadata: nil
      rpc_action :read_tasks_with_metadata_false, :read_with_metadata, show_metadata: false
      rpc_action :read_tasks_with_metadata_empty, :read_with_metadata, show_metadata: []
      rpc_action :read_tasks_with_metadata_one, :read_with_metadata, show_metadata: [:some_string]

      rpc_action :read_tasks_with_metadata_two, :read_with_metadata,
        show_metadata: [:some_string, :some_number]

      rpc_action :create_task_metadata_all, :create, show_metadata: nil
      rpc_action :create_task_metadata_false, :create, show_metadata: false
      rpc_action :create_task_metadata_empty, :create, show_metadata: []
      rpc_action :create_task_metadata_one, :create, show_metadata: [:some_string]
      rpc_action :create_task_metadata_two, :create, show_metadata: [:some_string, :some_number]

      rpc_action :update_task_metadata_all, :update, show_metadata: nil
      rpc_action :update_task_metadata_false, :update, show_metadata: false
      rpc_action :update_task_metadata_empty, :update, show_metadata: []
      rpc_action :update_task_metadata_one, :update, show_metadata: [:some_string]
      rpc_action :update_task_metadata_two, :update, show_metadata: [:some_string, :some_number]

      rpc_action :destroy_task_metadata_all, :destroy, show_metadata: nil
      rpc_action :destroy_task_metadata_false, :destroy, show_metadata: false
      rpc_action :destroy_task_metadata_empty, :destroy, show_metadata: []
      rpc_action :destroy_task_metadata_one, :destroy, show_metadata: [:some_string]
      rpc_action :destroy_task_metadata_two, :destroy, show_metadata: [:some_string, :some_number]

      rpc_action :read_tasks_with_typed_map_metadata, :read_with_typed_map_metadata,
        show_metadata: nil

      rpc_action :read_tasks_with_unconstrained_map_metadata,
                 :read_with_unconstrained_map_metadata,
                 show_metadata: nil

      rpc_action :create_task_with_unconstrained_map_metadata,
                 :create_with_unconstrained_map_metadata,
                 show_metadata: nil
    end

    resource AshTypescript.Test.PostComment
    resource AshTypescript.Test.MapFieldResource
    resource AshTypescript.Test.EmptyResource

    resource AshTypescript.Test.NoRelationshipsResource do
      rpc_action :read_no_relationships, :read
    end

    resource AshTypescript.Test.Content do
      rpc_action :list_content, :read
      rpc_action :get_content, :get_by_id
      rpc_action :create_content, :create
      rpc_action :update_content, :update
      rpc_action :destroy_content, :destroy
    end

    resource AshTypescript.Test.Article do
      rpc_action :get_important_dates, :get_important_dates
      rpc_action :get_publication_date, :get_publication_date
      rpc_action :create_article_with_optional_hero_image, :create_with_optional_hero_image

      rpc_action :update_article_with_required_hero_image_alt,
                 :update_with_required_hero_image_alt
    end

    resource AshTypescript.Test.Subscription do
      rpc_action :list_subscriptions, :read
      rpc_action :create_subscription, :create
      rpc_action :update_subscription, :update
      rpc_action :destroy_subscription, :destroy

      # Test identity using fields with field_names mappings (is_active? -> isActive)
      # This tests that identity input/output correctly applies field name formatting
      rpc_action :update_subscription_by_user_status, :update, identities: [:by_user_and_status]

      rpc_action :update_subscription_by_identity, :update,
        identities: [:_primary_key, :by_user_and_status]

      rpc_action :destroy_subscription_by_user_status, :destroy, identities: [:by_user_and_status]
    end

    resource AshTypescript.Test.TenantSetting do
      rpc_action :list_tenant_settings, :read
      rpc_action :create_tenant_setting, :create
      rpc_action :update_tenant_setting, :update
      rpc_action :destroy_tenant_setting, :destroy
    end

    # Input parsing stress test resource - covers all edge cases for input formatting
    resource AshTypescript.Test.InputParsing.Resource do
      rpc_action :list_input_parsing, :read
      rpc_action :get_input_parsing, :get_by_id
      rpc_action :create_input_parsing, :create
      rpc_action :create_input_parsing_with_args, :create_with_args
      rpc_action :update_input_parsing, :update
      rpc_action :destroy_input_parsing, :destroy
      rpc_action :search_input_parsing, :search
      rpc_action :process_data_input_parsing, :process_data
      # New actions for exhaustive input parsing coverage
      rpc_action :process_profile_input_parsing, :process_profile
    end

    # Test resource for `Rpc.StructFieldFilteringTest` — exercises public-field
    # filtering on struct values. No rpc_actions needed; presence in the
    # typescript_rpc block alone makes it a reachability root so it shows up
    # in the manifest's resource_lookup.
    resource AshTypescript.Test.StructFilterUser

    # Test resource for nested map field formatting bugs
    resource AshTypescript.Test.NestedMapResource do
      rpc_action :list_users_map, :list_users_map
      rpc_action :get_metrics, :get_metrics
      rpc_action :get_nested_stats, :get_nested_stats
      rpc_action :get_metadata_report, :get_metadata_report
    end

    # Declared-fields custom types in every position (sub-field selection)
    resource AshTypescript.Test.SubfieldItem do
      rpc_action :list_subfield_items, :read
      rpc_action :create_subfield_item, :create
      rpc_action :list_subfield_items_denied, :read, denied_loads: [:display_palette]
      rpc_action :quote_price, :quote_price
      rpc_action :quote_palette, :quote_palette
      rpc_action :quote_coords, :quote_coords
      rpc_action :quote_point, :quote_point
      rpc_action :quote_prices, :quote_prices
      rpc_action :quote_palettes, :quote_palettes
      rpc_action :quote_coords_list, :quote_coords_list
      rpc_action :quote_points, :quote_points
      rpc_action :quote_positive_price, :quote_positive_price
      rpc_action :quote_brand_palette, :quote_brand_palette
      rpc_action :quote_precise_coords, :quote_precise_coords
      rpc_action :quote_grid_point, :quote_grid_point
      rpc_action :quote_positive_prices, :quote_positive_prices
      rpc_action :quote_brand_palettes, :quote_brand_palettes
      rpc_action :quote_precise_coords_list, :quote_precise_coords_list
      rpc_action :quote_grid_points, :quote_grid_points
      rpc_action :quote_summary, :quote_summary
      rpc_action :quote_pair, :quote_pair

      typed_query :subfield_item_selection, :read do
        ts_fields_const_name "subfieldItemSelection"
        ts_result_type_name "SubfieldItemSelectionResult"

        fields [
          :id,
          %{price: [:currency, :amount]},
          %{palette: [:accent]},
          %{coords: [:lat, :recorded_at]},
          %{point: [:x]},
          %{brand_palette: [:accent]},
          %{pick_palette: %{args: %{pick: "second"}, fields: [:accent]}},
          %{offers: [%{price: [:amount]}]}
        ]
      end
    end

    resource AshTypescript.Test.SubfieldOffer do
      rpc_action :list_subfield_offers, :read
    end
  end

  resources do
    resource AshTypescript.Test.Todo
    resource AshTypescript.Test.TodoComment
    resource AshTypescript.Test.User
    resource AshTypescript.Test.UserSettings
    resource AshTypescript.Test.OrgTodo
    resource AshTypescript.Test.OrgComment
    resource AshTypescript.Test.Task
    resource AshTypescript.Test.NotExposed
    resource AshTypescript.Test.Post
    resource AshTypescript.Test.PostComment
    resource AshTypescript.Test.NoRelationshipsResource
    resource AshTypescript.Test.EmptyResource
    resource AshTypescript.Test.MapFieldResource
    resource AshTypescript.Test.Content
    resource AshTypescript.Test.Article
    resource AshTypescript.Test.Subscription
    resource AshTypescript.Test.TenantSetting
    resource AshTypescript.Test.InputParsing.Resource
    resource AshTypescript.Test.NestedMapResource
    resource AshTypescript.Test.StructFilterUser
    resource AshTypescript.Test.SubfieldItem
    resource AshTypescript.Test.SubfieldOffer
  end
end
