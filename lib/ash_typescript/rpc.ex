# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc do
  @moduledoc false

  defmodule RpcAction do
    @moduledoc """
    Struct representing an RPC action configuration.

    Defines the mapping between a named RPC endpoint and an Ash action.
    """
    defstruct [
      :name,
      :action,
      :namespace,
      :description,
      :deprecated,
      :see,
      :read_action,
      :show_metadata,
      :metadata_field_names,
      :get?,
      :get_by,
      :not_found_error?,
      :identities,
      :enable_filter?,
      :enable_sort?,
      :allowed_loads,
      :denied_loads,
      __spark_metadata__: nil
    ]
  end

  defmodule Resource do
    @moduledoc """
    Struct representing a resource's RPC configuration.

    Contains the resource module and lists of configured RPC actions
    and typed queries for that resource.
    """
    defstruct [:resource, :namespace, rpc_actions: [], typed_queries: [], __spark_metadata__: nil]
  end

  defmodule TypedQuery do
    @moduledoc """
    Struct representing a typed query configuration.

    A pre-configured read with fixed fields, run server-side with
    `AshTypescript.run_typed_query/4`; codegen emits its result type and its
    fields const.
    """
    defstruct [
      :name,
      :description,
      :ts_result_type_name,
      :ts_fields_const_name,
      :resource,
      :action,
      :fields,
      __spark_metadata__: nil
    ]
  end

  @typed_query %Spark.Dsl.Entity{
    name: :typed_query,
    target: TypedQuery,
    describe: """
    Define a typed query: a read action with a fixed field selection, run
    server-side with `AshTypescript.run_typed_query/4` (for example to pass page
    props to an Inertia page). A client request can't run it. Codegen emits its
    result type and a fields const that the client can pass to an RPC action to
    fetch the same shape again. See the [Typed Queries guide](../guides/typed-queries.md).
    """,
    examples: [
      """
      typed_query :list_todos_user_page, :read do
        description "Todos for the user dashboard page"
        fields [:id, :title, %{user: [:name]}]
      end
      """
    ],
    schema: [
      action: [
        type: :atom,
        doc: "The read action on the resource to query"
      ],
      name: [
        type: :atom,
        doc:
          "The name of the typed query. Without `ts_fields_const_name`, its formatted name is the generated fields const's, so it can't be a JavaScript reserved word (`:delete`, `:new`, …)"
      ],
      description: [
        type: :string,
        doc: "Description for the JSDoc comment of this typed query.",
        required: false
      ],
      ts_result_type_name: [
        type: :string,
        doc:
          "The name of the TypeScript type for the query result. Defaults to the typed query's name in PascalCase plus `Result` (`ListTodosUserPageResult`)."
      ],
      ts_fields_const_name: [
        type: :string,
        doc:
          "The name of the constant for the fields, that can be reused by the client to re-run the query. Defaults to the typed query's formatted name (`listTodosUserPage`). Not a JavaScript reserved word"
      ],
      fields: [
        type: {:list, :any},
        doc:
          "The fields to select, in the field-selection format with internal (Elixir) names, e.g. `[:id, %{user: [:name]}]`. Checked when the manifest compiles."
      ]
    ],
    args: [:name, :action]
  }

  @rpc_action %Spark.Dsl.Entity{
    name: :rpc_action,
    target: RpcAction,
    describe: """
    Define an RPC action that exposes a resource action to TypeScript clients.

    Metadata fields: Action metadata can be exposed via `show_metadata` option.
    Set to `nil` (default) or `true` to expose all metadata fields, `false` or `[]` to
    disable, or provide a list of atoms to expose those fields.

    Metadata field naming: Use `metadata_field_names` to map invalid metadata field names
    (e.g., `field_1`, `is_valid?`) to valid TypeScript identifiers.
    Example: `metadata_field_names [field_1: "field1", is_valid?: "isValid"]`

    Get options (read actions only, mutually exclusive):
    - `get?` - When true, runs the read action with `Ash.read_one` and returns a single
      record instead of a list. It takes no lookup key, so use it on an action that
      yields at most one record (for example one filtered to the actor); use `get_by`
      to look a record up by fields.
    - `get_by` - Looks a single record up by the listed fields (resource attributes),
      sent by the client as `getBy`.

    With either, when no record is found the response is a `not_found` error, or `null`
    with `not_found_error?: false`.
    """,
    schema: [
      name: [
        type: :atom,
        doc:
          "The name of the RPC-action. Its formatted name is the generated function's, so it must format to a TypeScript identifier that isn't a JavaScript reserved word (`:delete`, `:new`, `:import`, …), and the name can't contain `?` or an underscore before a digit."
      ],
      action: [
        type: :atom,
        doc: "The resource action to expose"
      ],
      namespace: [
        type: :string,
        doc:
          "Namespace for this action: shown in its JSDoc `@namespace` tag and used to group the manifests, and with `config :ash_typescript, enable_namespace_files: true` the name of a file that re-exports it (the function stays in the main RPC file). Overrides the resource/domain namespace.",
        required: false
      ],
      description: [
        type: :string,
        doc:
          "Custom description for the JSDoc comment. Always shown when set, overrides the action's internal description.",
        required: false
      ],
      deprecated: [
        type: {:or, [:boolean, :string]},
        doc:
          "Mark this action as deprecated. Set to true for a bare JSDoc `@deprecated` tag, or a string for a deprecation message (e.g., \"Use listTodosV2 instead\").",
        required: false
      ],
      see: [
        type: {:list, :atom},
        doc:
          "List of related RPC action names to reference in JSDoc @see tags (e.g., `see: [:list_todos, :create_todo]`).",
        default: []
      ],
      read_action: [
        type: :atom,
        doc:
          "The read action to use for update and destroy operations when finding records. It must be an existing `public?` read action of the resource, and is only accepted on update and destroy actions, both checked when the manifest compiles.",
        required: false
      ],
      show_metadata: [
        type: {:or, [nil, :boolean, {:list, :atom}]},
        doc:
          "Which metadata fields to expose (nil or true=all, false/[]=none, list=those fields)",
        default: nil
      ],
      metadata_field_names: [
        type: {:list, {:tuple, [:atom, :string]}},
        doc: "Map metadata field names to valid TypeScript identifiers (string values)",
        default: []
      ],
      get?: [
        type: :boolean,
        doc:
          "When true, runs the read action with `Ash.read_one` and returns a single record instead of a list. Takes no lookup key: use it on an action that yields at most one record, and `get_by` to look a record up by fields. A miss is a `not_found` error, or `null` with `not_found_error?: false`.",
        default: false
      ],
      get_by: [
        type: {:list, :atom},
        doc:
          "Looks a single record up by the specified fields (must be resource attributes), sent by the client as `getBy`. A miss is a `not_found` error, or `null` with `not_found_error?: false`.",
        default: []
      ],
      not_found_error?: [
        type: {:in, [true, false, nil]},
        doc:
          "When true (default from global config), returns an error if no record is found. When false, returns null. Only applies to get actions (get?, get_by, or action.get?). If not specified, uses the global config `config :ash_typescript, not_found_error?: true`.",
        default: nil
      ],
      identities: [
        type: {:list, :atom},
        doc:
          "List of identities that can be used to look up records for update/destroy actions. Use `:_primary_key` for the primary key, or identity names (the names in the resource's `identities` block, e.g. `:unique_email`). Defaults to `[:_primary_key]`. Use `[]` for actor-scoped actions that don't need a lookup key.",
        default: [:_primary_key]
      ],
      enable_filter?: [
        type: :boolean,
        doc:
          "When false, disables filter support for this read action. Passing a filter is a TypeScript error (the generated config types it as `never`; the resource's filter type is still generated), and a filter sent by the client is rejected with a `filter_not_supported` error (`details.reason: \"disabled\"`). Defaults to true.",
        default: true
      ],
      enable_sort?: [
        type: :boolean,
        doc:
          "When false, disables sort support for this read action. Passing a sort is a TypeScript error (the generated config types it as `never`), and a sort sent by the client is rejected with a `sort_not_supported` error (`details.reason: \"disabled\"`). Defaults to true.",
        default: true
      ],
      allowed_loads: [
        type: {:list, {:custom, __MODULE__, :validate_load_entry, []}},
        doc:
          "Restricts loadable fields to only those specified. Accepts atoms for simple fields or keyword lists for nested fields (e.g., `[:user, comments: [:author]]`). Under a union (attribute, calculation or aggregate, or an array of one), the next level names members, and a member holding a resource takes its fields (`content: [text: [:display_text]]`). Loads (relationships, calculations, aggregates) are restricted, never attributes: a bare embedded or union attribute or member restricts only the loads under it, its attributes stay selectable. Mutually exclusive with `denied_loads`. On a generic action, the paths start at the resource it returns; one returning no records takes neither option."
      ],
      denied_loads: [
        type: {:list, {:custom, __MODULE__, :validate_load_entry, []}},
        doc:
          "Denies loading of the specified fields. Accepts atoms for simple fields or keyword lists for nested fields (e.g., `[:user, comments: [:author]]`). Under a union (attribute, calculation or aggregate, or an array of one), the next level names members, and a member holding a resource takes its fields (`content: [text: [:display_text]]`). Loads (relationships, calculations, aggregates) are restricted, never attributes: a bare embedded or union attribute or member restricts only the loads under it, its attributes stay selectable. Mutually exclusive with `allowed_loads`. On a generic action, the paths start at the resource it returns; one returning no records takes neither option."
      ]
    ],
    args: [:name, :action]
  }

  @resource %Spark.Dsl.Entity{
    name: :resource,
    target: Resource,
    describe: "Define available RPC-actions for a resource",
    schema: [
      resource: [
        type: {:spark, Ash.Resource},
        doc: "The resource being configured"
      ],
      namespace: [
        type: :string,
        doc:
          "Default namespace for all actions in this resource (see `namespace` on `rpc_action`).",
        required: false
      ]
    ],
    args: [:resource],
    entities: [
      rpc_actions: [@rpc_action],
      typed_queries: [@typed_query]
    ]
  }

  @rpc %Spark.Dsl.Section{
    name: :typescript_rpc,
    describe: """
    Define available RPC-actions for resources in this domain.

    The error handler will be called with (error, context) and should return a modified
    error map, or `nil` to drop the error. If a module is provided, it must export a
    handle_error/2 function.

    Default error handler: {AshRpc.DefaultErrorHandler, :handle_error, []}

    Example:
    ```elixir
    error_handler {MyApp.CustomErrorHandler, :handle_error, []}
    # or
    error_handler MyApp.CustomErrorHandler
    ```

    Set `show_raised_errors?` to true in development to see full error details, and keep
    it false in production for security.
    """,
    schema: [
      error_handler: [
        type: {:or, [:mfa, :module]},
        doc: "An MFA or module that implements error handling for RPC operations.",
        default: {AshRpc.DefaultErrorHandler, :handle_error, []}
      ],
      show_raised_errors?: [
        type: :boolean,
        default: false,
        doc:
          "Send every error of this domain's actions as the raw exception (underscored exception name as `type`, `Exception.message/1`, empty `fields` and `vars`), validation errors included. Filter values the field's type can't cast keep their `invalid_filter_value` error. For debugging only."
      ],
      namespace: [
        type: :string,
        doc:
          "Default namespace for all resources in this domain (see `namespace` on `rpc_action`).",
        required: false
      ]
    ],
    entities: [
      @resource
    ]
  }

  use Spark.Dsl.Extension, sections: [@rpc]

  @doc false
  # The entry type of `allowed_loads` / `denied_loads`: a field name (atom) or
  # a `{field, list}` pair with entries, at every level. An empty list is
  # rejected: ash_rpc reads `{:deny, [x: []]}` as denying nothing and
  # `{:allow, [x: []]}` as forbidding `x`, and raises on both. Whether each
  # name is a loadable field is checked later, against the manifest
  # (`AshTypescript.Manifest.LoadPaths`).
  @spec validate_load_entry(term()) :: {:ok, term()} | {:error, String.t()}
  def validate_load_entry(entry) do
    case malformed_load_entry([entry], []) do
      nil ->
        {:ok, entry}

      {:empty, field, path} ->
        {:error,
         "#{inspect({field, []})} #{load_entry_place(path)} has no entries: " <>
           "write #{inspect(field)}"}

      {malformed, path} ->
        {:error,
         "#{inspect(malformed)} #{load_entry_place(path)} is not a load path entry " <>
           "(an entry is a field name atom or a {field, [entries]} pair)"}
    end
  end

  defp malformed_load_entry(loads, path) do
    Enum.find_value(loads, fn
      field when is_atom(field) ->
        nil

      {field, []} when is_atom(field) ->
        {:empty, field, path}

      {field, nested} when is_atom(field) and is_list(nested) ->
        malformed_load_entry(nested, path ++ [field])

      other ->
        {other, path}
    end)
  end

  defp load_entry_place([]), do: "at the top level"
  defp load_entry_place(path), do: "under #{Enum.join(path, ".")}"

  def codegen(args) do
    Mix.Task.reenable("ash_typescript.codegen")
    Mix.Task.run("ash_typescript.codegen", args)
  end

  @doc """
  Determines if tenant parameters are required in RPC requests.

  This checks the application configuration for :require_tenant_parameters.
  If true, tenant parameters are required for multitenant resources.
  If false (default), tenant will be extracted from the connection using
  Ash.PlugHelpers.get_tenant/1 (an explicitly provided tenant parameter still
  takes precedence).
  """
  def require_tenant_parameters? do
    Application.get_env(:ash_typescript, :require_tenant_parameters, false)
  end

  @doc """
  Determines if Zod schema generation is enabled.

  When true, generates Zod schemas alongside TypeScript types for runtime validation.
  Defaults to false (opt-in feature).
  """
  def generate_zod_schemas? do
    Application.get_env(:ash_typescript, :generate_zod_schemas, false)
  end

  @doc """
  Gets extra imports to inject into the generated Zod schema file.

  Use this when a `custom_types` entry's `zod` names a schema you authored in
  TypeScript rather than an inline `z.*` expression. Same shape as
  `import_into_generated`, but scoped to the Zod file so unrelated imports
  (hooks, custom types) don't leak into it.

  ## Configuration

      config :ash_typescript,
        zod_import_into_generated: [
          %{import_name: "CustomZodSchemas", file: "assets/js/customZodSchemas.ts"}
        ]

      # in the manifest module
      custom_types do
        scalar MyApp.ObjectId, :string do
          zod "CustomZodSchemas.objectId"
        end
      end

  ## Returns
  A list of `%{import_name: String.t(), file: String.t()}` maps, or an empty list.
  """
  def zod_import_into_generated do
    Application.get_env(:ash_typescript, :zod_import_into_generated, [])
  end

  @doc """
  Gets extra imports to inject into the generated Valibot schema file.

  The Valibot counterpart to `zod_import_into_generated/0`.

  ## Configuration

      config :ash_typescript,
        valibot_import_into_generated: [
          %{import_name: "CustomValibotSchemas", file: "assets/js/customValibotSchemas.ts"}
        ]

      # in the manifest module
      custom_types do
        scalar MyApp.ObjectId, :string do
          valibot "CustomValibotSchemas.objectId"
        end
      end

  ## Returns
  A list of `%{import_name: String.t(), file: String.t()}` maps, or an empty list.
  """
  def valibot_import_into_generated do
    Application.get_env(:ash_typescript, :valibot_import_into_generated, [])
  end

  @doc """
  Gets the Zod import path for generated TypeScript.

  This determines the import statement used in generated TypeScript files.
  Defaults to "zod" for standard npm package.
  Can be customized for different package managers or custom Zod builds.
  """
  def zod_import_path do
    Application.get_env(:ash_typescript, :zod_import_path, "zod")
  end

  @doc """
  Gets the suffix used for generated Zod schema constants.

  This determines the naming pattern for Zod schemas.
  Defaults to "ZodSchema" (e.g., createTodoZodSchema).
  """
  def zod_schema_suffix do
    Application.get_env(:ash_typescript, :zod_schema_suffix, "ZodSchema")
  end

  @doc """
  Determines if Valibot schema generation is enabled.

  When true, generates Valibot schemas alongside TypeScript types for runtime validation.
  Defaults to false (opt-in feature).
  """
  def generate_valibot_schemas? do
    Application.get_env(:ash_typescript, :generate_valibot_schemas, false)
  end

  @doc """
  Gets the Valibot import path for generated TypeScript.

  This determines the import statement used in generated TypeScript files.
  Defaults to "valibot" for standard npm package.
  Can be customized for different package managers or custom Valibot builds.
  """
  def valibot_import_path do
    Application.get_env(:ash_typescript, :valibot_import_path, "valibot")
  end

  @doc """
  Gets the suffix used for generated Valibot schema constants.

  This determines the naming pattern for Valibot schemas.
  Defaults to "ValibotSchema" (e.g., createTodoValibotSchema).
  """
  def valibot_schema_suffix do
    Application.get_env(:ash_typescript, :valibot_schema_suffix, "ValibotSchema")
  end

  @doc """
  Determines if Phoenix channel-based RPC actions should be generated.

  This controls whether channel functions are generated alongside fetch-based functions.
  Defaults to false.
  """
  def generate_phx_channel_rpc_actions? do
    Application.get_env(:ash_typescript, :generate_phx_channel_rpc_actions, false)
  end

  @doc """
  Determines whether to generate validation functions alongside RPC functions.

  This controls whether validation functions are generated alongside fetch-based functions.
  Defaults to false.
  """
  def generate_validation_functions? do
    Application.get_env(:ash_typescript, :generate_validation_functions, false)
  end

  @doc """
  Gets the global default for not_found_error? behavior on get actions.

  When true (default), get actions return an error if no record is found.
  When false, get actions return null instead of an error.

  Individual rpc_action configurations can override this global default.
  """
  def not_found_error? do
    Application.get_env(:ash_typescript, :not_found_error?, true)
  end

  @doc """
  Checks if RPC action hooks are enabled (either beforeRequest or afterRequest).

  Returns true if either beforeRequest or afterRequest hook is configured for RPC actions.
  """
  def rpc_action_hooks_enabled? do
    AshTypescript.rpc_action_before_request_hook() != nil ||
      AshTypescript.rpc_action_after_request_hook() != nil
  end

  @doc """
  Checks if RPC validation hooks are enabled (either beforeRequest or afterRequest).

  Returns true if either beforeRequest or afterRequest hook is configured for validations.
  """
  def rpc_validation_hooks_enabled? do
    AshTypescript.rpc_validation_before_request_hook() != nil ||
      AshTypescript.rpc_validation_after_request_hook() != nil
  end

  @doc """
  Checks if RPC action channel hooks are enabled (either beforeChannelPush or afterChannelResponse).

  Returns true if either beforeChannelPush or afterChannelResponse hook is configured for RPC actions.
  """
  def rpc_action_channel_hooks_enabled? do
    AshTypescript.rpc_action_before_channel_push_hook() != nil ||
      AshTypescript.rpc_action_after_channel_response_hook() != nil
  end

  @doc """
  Checks if RPC validation channel hooks are enabled (either beforeChannelPush or afterChannelResponse).

  Returns true if either beforeChannelPush or afterChannelResponse hook is configured for validations.
  """
  def rpc_validation_channel_hooks_enabled? do
    AshTypescript.rpc_validation_before_channel_push_hook() != nil ||
      AshTypescript.rpc_validation_after_channel_response_hook() != nil
  end

  @doc """
  Gets the configured manifest file path, or nil if manifest generation is disabled.

  When set to a file path, generates a MANIFEST.md file at that location.
  When nil (default), manifest generation is disabled.

  Example config:
      config :ash_typescript, manifest_file: "./test/ts/MANIFEST.md"
  """
  def manifest_file do
    Application.get_env(:ash_typescript, :manifest_file)
  end

  @doc """
  Gets the configured path for the JSON manifest file.

  When set, `mix ash_typescript.codegen` generates a machine-readable JSON manifest
  alongside the TypeScript output. This manifest contains structured metadata about
  every RPC action (function names, types, pagination, variants) that third-party
  packages can consume to generate typed wrappers (e.g., TanStack Query integrations).

  Example config:
      config :ash_typescript, json_manifest_file: "./assets/js/ash_rpc_manifest.json"
  """
  def json_manifest_file do
    Application.get_env(:ash_typescript, :json_manifest_file)
  end

  @doc """
  Controls how `filename` is formatted in the JSON manifest `files` entries.

  - `:relative` (default) — path relative to the manifest file (e.g., `./generated.ts`, `../other/file.ts`)
  - `:absolute` — absolute filesystem path (e.g., `/home/user/app/assets/js/generated.ts`)
  - `:basename` — bare filename only (e.g., `generated.ts`)

  Example config:
      config :ash_typescript, json_manifest_filename_format: :relative
  """
  def json_manifest_filename_format do
    Application.get_env(:ash_typescript, :json_manifest_filename_format, :relative)
  end

  @doc """
  Gets the Phoenix import path for generated TypeScript.

  This determines the import statement used for Phoenix channels in generated TypeScript files.
  Defaults to "phoenix" for standard npm package.
  Can be customized for different package managers or custom Phoenix builds.
  """
  def phoenix_import_path do
    Application.get_env(:ash_typescript, :phoenix_import_path, "phoenix")
  end

  @doc """
  Determines if namespace file generation is enabled.

  When true, codegen also writes one file per namespace (into
  `namespace_output_dir/0`) that re-exports that namespace's functions, types
  and schemas; the functions stay in the main RPC file. When false (default),
  no namespace files are written.
  """
  def enable_namespace_files? do
    Application.get_env(:ash_typescript, :enable_namespace_files, false)
  end

  @doc """
  Gets the output directory for namespace files.

  When nil, namespace files are written to the same directory as the main output file.
  """
  def namespace_output_dir do
    Application.get_env(:ash_typescript, :namespace_output_dir)
  end

  @doc """
  Determines if Ash internals should be included in JSDoc comments.

  When true, JSDoc includes @resource (Elixir module), @internalActionName (Ash action name),
  and the action's description if present.
  When false (default), only the default description, @actionType, and @namespace are included.
  """
  def add_ash_internals_to_jsdoc? do
    Application.get_env(:ash_typescript, :add_ash_internals_to_jsdoc, false)
  end

  @doc """
  Determines if Ash internals should be included in the manifest file.

  When true, manifest includes resource module paths, internal Ash action names,
  and the action's description if present.
  When false (default), only public-facing info is included (rpc_action descriptions,
  default descriptions).
  """
  def add_ash_internals_to_manifest? do
    Application.get_env(:ash_typescript, :add_ash_internals_to_manifest, false)
  end

  @doc """
  Determines if a resource requires a tenant parameter.

  A resource requires a tenant if it has multitenancy configured and global? is false (default).
  """
  def requires_tenant?(resource) do
    case AshTypescript.resource_lookup() |> Map.get(resource) do
      %Ash.Info.Manifest.Resource{multitenancy: %{strategy: strategy, global?: global?}}
      when strategy in [:attribute, :context] ->
        not global?

      _ ->
        false
    end
  end

  @doc """
  Determines if a resource should have tenant parameters in the generated TypeScript interface.

  This combines resource multitenancy requirements with the configuration setting.
  """
  def requires_tenant_parameter?(resource) do
    requires_tenant?(resource) and require_tenant_parameters?()
  end
end
