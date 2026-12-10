# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.TypedController.Dsl do
  @moduledoc """
  Spark DSL extension for defining typed controller routes.

  This extension generates TypeScript path helpers, typed fetch functions with
  input and result types (in the default `:full` mode), Zod/Valibot schemas for
  route arguments (when schema generation is enabled), and a thin Phoenix
  controller from routes configured in the DSL. This is a standalone Spark DSL —
  not attached to `Ash.Resource`. List the module in the manifest module's
  `typed_controllers:` option and set `config :ash_typescript, router: ...` (see
  `AshTypescript.TypedController`).

  Routes contain colocated arguments and handler functions (inline closures or
  handler modules implementing `AshTypescript.TypedController.Route`).

  ## Usage

  Three syntaxes are supported for defining routes:

      defmodule MyApp.Session do
        use AshTypescript.TypedController

        typed_controller do
          module_name MyAppWeb.SessionController

          # Verb shortcut (preferred)
          post :login do
            run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "OK") end
            argument :code, :string, allow_nil?: false
            argument :remember_me, :boolean
          end

          # Positional method arg
          route :auth, :get do
            run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "Auth") end
          end

          # Method defaults to :get when omitted
          route :home do
            run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "Home") end
          end
        end
      end
  """

  defmodule RouteArgument do
    @moduledoc """
    Struct representing a route argument configuration.
    """
    defstruct [
      :name,
      :type,
      :constraints,
      :default,
      allow_nil?: true,
      __spark_metadata__: nil
    ]
  end

  defmodule Route do
    @moduledoc """
    Struct representing a route configuration.

    Defines a controller action with its HTTP method, handler, and arguments.
    """
    defstruct [
      :name,
      :method,
      :run,
      :description,
      :deprecated,
      :zod_schema_name,
      :valibot_schema_name,
      :namespace,
      :returns,
      constraints: [],
      see: [],
      arguments: [],
      __spark_metadata__: nil
    ]
  end

  @route_argument %Spark.Dsl.Entity{
    name: :argument,
    target: RouteArgument,
    describe: "Define an argument for this route.",
    schema: [
      name: [
        type: :atom,
        required: true,
        doc: "The argument name"
      ],
      type: [
        # Same spec Ash uses for action arguments, so every form Ash accepts
        # works here too — including `{:array, inner_type}`.
        type: Ash.OptionsHelpers.ash_type(),
        required: true,
        doc: """
        The Ash type (e.g. `:string`, `:boolean`, `{:array, :string}`, a typed map).
        Plain data only: resources, embedded resources, unions and recursive types
        are rejected at any depth when the manifest module compiles.
        """
      ],
      constraints: [
        type: :keyword_list,
        required: false,
        default: [],
        doc: "Type constraints"
      ],
      allow_nil?: [
        type: :boolean,
        required: false,
        default: true,
        doc:
          "Whether this argument can be nil. Set to false to make it required (unless it has a `default`)."
      ],
      default: [
        type: :any,
        required: false,
        doc:
          "Value used when the request omits the argument, whatever `allow_nil?`, like a " <>
            "create/update action argument. A literal is cast and constraint-checked at compile " <>
            "time (an invalid one is a compile error, and so is one that casts to nil when " <>
            "`allow_nil?` is false); a zero-arity function or `{m, f, a}` is " <>
            "called on each request and its result cast and checked. " <>
            "A sent `null` (or a value that casts to `nil`) " <>
            "stays `nil`, and is a `required` error when `allow_nil?` is false. " <>
            "An argument with a default is optional in the generated TypeScript; in a GET " <>
            "route's query string, where `null` is omitted, a nilable one also takes no `null`."
      ]
    ],
    args: [:name, :type]
  }

  # Schema options shared by @route and verb shortcut entities
  @common_route_schema [
    name: [
      type: :atom,
      required: true,
      doc:
        "The controller action name (e.g. :login, :auth). It names the generated functions, so it must give valid TypeScript names: no `?` or underscore before a digit, and, for a route with a fetch function (a mutation, or a GET with `returns`, in `:full` mode), not a JavaScript reserved word (`:delete`, `:new`, `:import`, …)"
    ],
    run: [
      type: {:or, [{:fun, 2}, :atom]},
      required: true,
      doc:
        "The handler — an fn/2 closure or a module implementing AshTypescript.TypedController.Route"
    ],
    description: [
      type: :string,
      required: false,
      doc:
        "JSDoc description for the route's generated path helper and fetch function (replaces the default `Path helper for …` / `POST …` line)."
    ],
    deprecated: [
      type: {:or, [:boolean, :string]},
      required: false,
      doc:
        "Mark this route as deprecated. Set to true for a default message, or provide a custom deprecation notice."
    ],
    see: [
      type: {:list, :atom},
      required: false,
      default: [],
      doc:
        "List of related route names to reference in JSDoc @see tags. Each tag names the route's generated function: its fetch function, or its path helper when it has none."
    ],
    zod_schema_name: [
      type: :string,
      required: false,
      doc:
        "Override the generated Zod schema name (used as-is for the exported const). Use when the default name collides with an RPC action's Zod schema."
    ],
    valibot_schema_name: [
      type: :string,
      required: false,
      doc:
        "Override the generated Valibot schema name (used as-is for the exported const). Use when the default name collides with an RPC action's Valibot schema."
    ],
    namespace: [
      type: :string,
      required: false,
      doc:
        "Namespace for this route: with `config :ash_typescript, enable_controller_namespace_files: true`, the name of a file that re-exports it (the helpers stay in the routes file). Overrides controller-level namespace."
    ],
    returns: [
      # Same spec Ash uses for generic action `returns`.
      type: Ash.OptionsHelpers.ash_type(),
      required: false,
      doc: """
      The Ash type of the JSON response body, used to generate a TypeScript result
      type (and a fetch function for GET routes). Plain data only: resources,
      embedded resources, unions and recursive types are rejected at any depth
      when the manifest module compiles. The handler still sends the body; use
      `AshTypescript.TypedController.json/2` to format it to match.
      """
    ],
    constraints: [
      type: :keyword_list,
      required: false,
      default: [],
      doc: "Constraints for the `returns` type."
    ]
  ]

  @route %Spark.Dsl.Entity{
    name: :route,
    target: Route,
    describe: """
    Define a route that maps a controller action to a handler.

    Supports three syntaxes:
    - `route :name, :post do ... end` (positional method arg)
    - `route :name do ... end` (defaults to GET)
    - `post :name do ... end` (verb shortcut)

    The handler can be an inline function (fn/2) or a module implementing
    the `AshTypescript.TypedController.Route` behaviour. Handlers receive
    `(conn, params)` and must return a `%Plug.Conn{}`.
    """,
    entities: [arguments: [@route_argument]],
    schema:
      [
        method: [
          type: {:in, [:get, :post, :patch, :put, :delete]},
          required: false,
          default: :get,
          doc:
            "The HTTP method the route is meant for. Defaults to :get. The router's verb " <>
              "wins: the generated code uses the verb the router mounts the action with, and " <>
              "codegen warns when the two differ."
        ]
      ] ++ @common_route_schema,
    args: [:name, {:optional, :method}]
  }

  # Verb shortcut entities — e.g. `get :login do ... end`, `post :login do ... end`
  @verb_shortcuts (for method <- [:get, :post, :patch, :put, :delete] do
                     %Spark.Dsl.Entity{
                       name: method,
                       target: Route,
                       describe:
                         "Define a #{method |> to_string() |> String.upcase()} route. Shorthand for `route :name, :#{method}`. " <>
                           "For a mounted route, the router's verb decides the generated code; codegen warns when it differs.",
                       entities: [arguments: [@route_argument]],
                       auto_set_fields: [method: method],
                       schema: @common_route_schema,
                       args: [:name]
                     }
                   end)

  @typed_controller %Spark.Dsl.Section{
    name: :typed_controller,
    describe: "Define typed controller routes",
    entities: [@route | @verb_shortcuts],
    schema: [
      module_name: [
        type: :atom,
        required: true,
        doc:
          "The module name for the generated Phoenix controller (e.g. MyAppWeb.SessionController)"
      ],
      namespace: [
        type: :string,
        required: false,
        doc:
          "Default namespace for all routes in this controller (see `namespace` on a route). Can be overridden per-route."
      ]
    ]
  }

  use Spark.Dsl.Extension,
    sections: [@typed_controller],
    transformers: [
      AshTypescript.TypedController.Transformers.FoldArgumentConstraints,
      AshTypescript.TypedController.Transformers.GenerateController
    ],
    verifiers: [AshTypescript.TypedController.Verifiers.VerifyTypedController]
end
