# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Test.Session do
  @moduledoc """
  Test module for typed controller extension testing.
  A session management controller with login/logout and provider management.
  """
  use AshTypescript.TypedController

  typed_controller do
    module_name AshTypescript.Test.SessionController
    namespace "auth"

    # Verb shortcut syntax — `get :name do ... end`
    get :auth do
      run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "Auth") end
    end

    # Verb shortcut with arguments
    get :provider_page do
      run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "ProviderPage") end
      argument :provider, :string, allow_nil?: false
      argument :tab, :string
    end

    # A path param named by a reserved word: bound as `newParam` under
    # `typed_controller_path_params_style: :args` (the `path_params_args`
    # codegen variant)
    get :item_page do
      run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "ItemPage") end
      argument :new, :string, allow_nil?: false
    end

    # Positional method arg syntax — `route :name, :get do ... end`
    route :search, :get do
      run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "Search") end
      argument :q, :string, allow_nil?: false
      argument :page, :integer
      # Array argument — pins `{:array, inner}` support end-to-end: query-string
      # serialization, constraint folding, validation schemas and runtime cast
      argument :tags, {:array, :string}, constraints: [items: [min_length: 2]]

      # GET route returns — result type is exported alongside the path helper
      returns {:array, :map}

      constraints items: [
                    fields: [
                      id: [type: :uuid, allow_nil?: false],
                      title: [type: :string],
                      tag_names: [type: {:array, :string}, allow_nil?: false]
                    ]
                  ]
    end

    # Verb shortcut for POST
    post :login do
      run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "LoggedIn") end
      see [:auth, :logout]
      argument :code, :string, allow_nil?: false
      argument :remember_me, :boolean

      returns :map

      constraints fields: [
                    user_id: [type: :uuid, allow_nil?: false],
                    remember_me: [type: :boolean],
                    session: [
                      type: :map,
                      allow_nil?: false,
                      constraints: [fields: [expires_at: [type: :utc_datetime]]]
                    ]
                  ]
    end

    # Positional method arg for POST
    route :logout, :post do
      run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "LoggedOut") end
    end

    # Verb shortcut for PATCH
    patch :update_provider do
      run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "ProviderUpdated") end
      argument :provider, :string, allow_nil?: false
      argument :enabled, :boolean, allow_nil?: false
      argument :display_name, :string

      # NewType with typescript_field_names — exercises field name mapping
      returns AshTypescript.Test.CustomMetadata
    end

    # Default method (omitted = :get) with namespace override
    route :profile do
      namespace "account"
      run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "Profile") end
      argument :user_id, :string
      argument :bio, :string

      # A map without `fields` constraints is untyped
      returns :map
    end

    # Verb shortcuts for PUT and DELETE
    put :replace_provider do
      run fn conn, params ->
        Plug.Conn.send_resp(conn, 200, "ProviderReplaced=#{params.name}")
      end

      argument :name, :string, allow_nil?: false
    end

    delete :remove_provider do
      run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "ProviderRemoved") end
    end

    route :raise_error, :post do
      run fn _conn, _params -> raise "test error for show_raised_errors" end
    end

    post :echo_params do
      run fn conn, params ->
        # Echoes received params as JSON so tests can inspect them
        json_params = Map.new(params, fn {k, v} -> {to_string(k), v} end)
        body = Jason.encode!(%{params: json_params})

        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.send_resp(200, body)
      end

      argument :name, :string, allow_nil?: false
      argument :count, :integer
      argument :active, :boolean
      argument :bio, :string
    end

    post :register do
      run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "Registered") end

      argument :username, :string,
        allow_nil?: false,
        constraints: [min_length: 3, max_length: 20, match: ~r/^[a-zA-Z0-9_]+$/]

      argument :email, :string,
        allow_nil?: false,
        constraints: [match: ~r/^[^@]+@[^@]+\.[^@]+$/]

      argument :age, :integer,
        allow_nil?: false,
        constraints: [min: 13, max: 120]

      argument :score, :float, constraints: [min: 0, max: 100]

      argument :bio, :string, constraints: [max_length: 500]

      argument :invite_code, :string, constraints: [min_length: 8, max_length: 8]

      # NewType reachable only from this route, not from RPC
      returns AshTypescript.Test.RouteResultSummary
    end

    # Arguments with defaults: an omitted one gets the default, whatever
    # allow_nil?, so both are optional in TS; a sent null stays null (required
    # for page_size, nil for label)
    post :defaults do
      argument :page_size, :integer, allow_nil?: false, default: 25
      argument :label, :string, default: "none"

      returns :map

      constraints fields: [
                    page_size: [type: :integer, allow_nil?: false],
                    label: [type: :string, allow_nil?: true]
                  ]

      run fn conn, params ->
        AshTypescript.TypedController.json(conn, %{
          page_size: params.page_size,
          label: params.label
        })
      end
    end

    # A custom scalar whose TypeScript names an `import_into_generated` module
    # (`CustomTypes.PriorityScore`): the routes file must import it, in both
    # `typed_controller_mode`s
    get :score_lookup do
      argument :score, AshTypescript.Test.Todo.PriorityScore
      returns :map

      constraints fields: [
                    score: [type: AshTypescript.Test.Todo.PriorityScore, allow_nil?: false]
                  ]

      run fn conn, _params -> AshTypescript.TypedController.json(conn, %{score: 1}) end
    end

    route :create_task, :post do
      run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "TaskCreated") end
      zod_schema_name "createTaskRouteZodSchema"
      valibot_schema_name "createTaskRouteValibotSchema"

      argument :title, :string, allow_nil?: false, constraints: [min_length: 1, max_length: 200]

      argument :metadata, :map,
        allow_nil?: false,
        constraints: [
          fields: [notes: [type: :string], priority_level: [type: :integer]]
        ]

      argument :priority, :integer, constraints: [min: 1, max: 5]

      returns :integer
    end
  end
end
