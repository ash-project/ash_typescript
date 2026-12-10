# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Codegen.TypeMapper do
  @moduledoc false
  # Maps Ash types to TypeScript types using unified type-driven dispatch.
  #
  # This module provides a unified approach to type mapping with a single core
  # dispatcher (`map_type/3`) that handles both input and output directions.
  #
  # An aliased scalar (`AshTypescript.Codegen.ScalarAliases`) renders as its
  # alias name at every position; `expand_scalar/2` gives its TypeScript.

  alias Ash.Info.Manifest.Type
  alias AshTypescript.Codegen.ClientNames
  alias AshTypescript.Codegen.CustomTypeAliases
  alias AshTypescript.Codegen.Helpers
  alias AshTypescript.Codegen.ScalarAliases
  alias AshTypescript.CustomTypes.Scalar
  alias AshTypescript.Manifest.Custom
  alias AshTypescript.TypeSystem.Introspection

  # ─────────────────────────────────────────────────────────────────
  # Type Constants
  # ─────────────────────────────────────────────────────────────────

  # Kind → TypeScript type mapping for %Ash.Info.Manifest.Type{} dispatch.
  # Used as a fallback when the module isn't a direct Ash primitive
  # (e.g., NewTypes wrapping primitives).
  @kind_to_ts %{
    :string => "string",
    :ci_string => "string",
    :integer => "number",
    :float => "number",
    :decimal => "Decimal",
    :boolean => "boolean",
    :uuid => "UUID",
    :date => "AshDate",
    :time => "Time",
    :time_usec => "TimeUsec",
    :datetime => "DateTime",
    :utc_datetime => "UtcDateTime",
    :utc_datetime_usec => "UtcDateTimeUsec",
    :naive_datetime => "NaiveDateTime",
    :duration => "Duration",
    :binary => "Binary",
    :term => "any",
    :atom => "string",
    :any => "any"
  }

  @primitives %{
    Ash.Type.String => "string",
    Ash.Type.CiString => "string",
    Ash.Type.Integer => "number",
    Ash.Type.Float => "number",
    Ash.Type.Decimal => "Decimal",
    Ash.Type.Boolean => "boolean",
    Ash.Type.UUID => "UUID",
    Ash.Type.UUIDv7 => "UUIDv7",
    Ash.Type.Date => "AshDate",
    Ash.Type.Time => "Time",
    Ash.Type.TimeUsec => "TimeUsec",
    Ash.Type.DateTime => "DateTime",
    Ash.Type.UtcDatetime => "UtcDateTime",
    Ash.Type.UtcDatetimeUsec => "UtcDateTimeUsec",
    Ash.Type.NaiveDatetime => "NaiveDateTime",
    Ash.Type.Duration => "Duration",
    Ash.Type.DurationName => "DurationName",
    Ash.Type.Binary => "Binary",
    Ash.Type.UrlEncodedBinary => "UrlEncodedBinary",
    Ash.Type.File => "File",
    Ash.Type.Function => "Function",
    Ash.Type.Term => "any",
    Ash.Type.Vector => "AshVector",
    Ash.Type.Module => "ModuleName"
  }

  @aggregate_kinds %{
    :count => "number",
    :sum => "number",
    :avg => "number",
    :exists => "boolean",
    :min => "any",
    :max => "any",
    :first => "any",
    :last => "any",
    :list => "any[]",
    :custom => "any"
  }

  @aggregate_atoms Map.keys(@aggregate_kinds)

  # ─────────────────────────────────────────────────────────────────
  # Public API (backward compatible)
  # ─────────────────────────────────────────────────────────────────

  @type direction :: :input | :output

  @doc """
  Maps an Ash type to a TypeScript type for input schemas.
  Backward compatible wrapper around map_type/3.
  """
  def get_ts_input_type(%Ash.Info.Manifest.Field{type: type}) do
    map_type(type, [], :input)
  end

  def get_ts_input_type(%Ash.Info.Manifest.Argument{type: type}) do
    map_type(type, [], :input)
  end

  def get_ts_input_type(%{type: type, constraints: constraints}) do
    map_type(type, constraints, :input)
  end

  @doc """
  Maps an Ash type to a TypeScript type for output schemas.
  Backward compatible wrapper around map_type/3.
  """
  def get_ts_type(type_and_constraints, select_and_loads \\ nil)

  def get_ts_type(%Ash.Info.Manifest.Field{type: type}, _select_and_loads) do
    map_type(type, [], :output)
  end

  def get_ts_type(%Ash.Info.Manifest.Argument{type: type}, _select_and_loads) do
    map_type(type, [], :output)
  end

  def get_ts_type(%Ash.Info.Manifest.Metadata{type: type}, _select_and_loads) do
    map_type(type, [], :output)
  end

  # Handle aggregate kind atoms directly
  def get_ts_type(kind, _) when is_atom(kind) and kind in @aggregate_atoms do
    Map.get(@aggregate_kinds, kind)
  end

  # Handle nil type
  def get_ts_type(%{type: nil}, _), do: "null"

  # Handle maps without constraints key (legacy format)
  def get_ts_type(%{type: type} = attr, select_and_loads)
      when not is_map_key(attr, :constraints) do
    get_ts_type(%{type: type, constraints: []}, select_and_loads)
  end

  # Handle maps with type/constraints
  def get_ts_type(%{type: type, constraints: constraints}, _select_and_loads) do
    map_type(type, constraints, :output)
  end

  # ─────────────────────────────────────────────────────────────────
  # Core Dispatcher
  # ─────────────────────────────────────────────────────────────────

  @doc """
  Maps an Ash type to a TypeScript type string.

  ## Parameters
  - `type` - The Ash type (`%Ash.Info.Manifest.Type{}`, atom or tuple)
  - `constraints` - Type constraints
  - `direction` - :input or :output

  ## Returns
  A TypeScript type string.
  """
  @spec map_type(atom() | tuple() | Ash.Info.Manifest.Type.t(), keyword(), direction()) ::
          String.t()
  def map_type(type, constraints, direction)

  # Nil type
  def map_type(nil, _constraints, _direction), do: "null"

  # ── %Ash.Info.Manifest.Type{} dispatch ──────────────────────────────────
  # Eliminates unwrap_new_type + cond cascade when pre-resolved types
  # are available (e.g., from ResourceBuilder or persisted Resource specs).
  def map_type(%Ash.Info.Manifest.Type{} = type_info, _constraints, direction),
    do: map_type_info(type_info, direction, false)

  # Aggregate kind atoms (e.g., :count, :sum) are not real Ash types
  # and are not handled by TypeResolver. Handle them directly.
  def map_type(type, _constraints, _direction)
      when is_atom(type) and is_map_key(@aggregate_kinds, type) do
    Map.get(@aggregate_kinds, type)
  end

  # :map atom (Ecto shorthand, not Ash.Type.Map) is not handled by TypeResolver.
  def map_type(:map, _constraints, _direction), do: AshTypescript.untyped_map_type()

  def map_type(type, constraints, direction) do
    # Build an %Ash.Info.Manifest.Type{} from raw Ash types for backward compatibility
    type_info = Ash.Info.Manifest.Generator.TypeResolver.resolve(type, constraints)
    map_type(type_info, constraints, direction)
  end

  # `custom_fields?` is true for a member of a declared custom type's
  # definition: a scalar entry's base mapping then uses the member's own
  # constraints. It follows arrays, and nested containers set their own.
  defp map_type_info(%Type{} = type_info, direction, custom_fields?) do
    case type_info.kind do
      :type_ref ->
        # Resolve the named type module to its full definition and re-dispatch.
        # An aliased type is referenced by its input alias at input positions
        # and by its schema alias at output (schema) positions.
        full_type = Introspection.named_type_definition(type_info.module)

        alias_name =
          case direction do
            :input -> CustomTypeAliases.input_name(full_type)
            :output -> CustomTypeAliases.schema_name(full_type)
          end

        alias_name || map_type(full_type, [], direction)

      :array ->
        inner_ts = map_type_info(type_info.item_type, direction, custom_fields?)
        wrap_array(inner_ts, type_info, direction)

      kind when kind in [:resource, :embedded_resource] ->
        resource = type_info.resource_module || type_info.module
        map_resource(resource, direction)

      :enum ->
        map_enum_from_type(type_info)

      :union ->
        map_union(type_info, direction)

      :struct ->
        map_struct(type_info, direction)

      kind when kind in [:map, :keyword, :tuple] ->
        map_typed_container(type_info, direction)

      _ ->
        # For primitive kinds: check module lookup, then the shared
        # unknown-module accept-list, then the kind table.
        case Map.get(@primitives, type_info.module) do
          nil -> map_unclassified(type_info, direction: direction, custom_fields?: custom_fields?)
          ts -> ts
        end
    end
  end

  @doc false
  # A manifest kind the kind table maps to a TypeScript type: the kinds a
  # NewType over a primitive can have.
  @spec primitive_kind?(atom()) :: boolean()
  def primitive_kind?(kind), do: Map.has_key?(@kind_to_ts, kind)

  @doc false
  # A type module mapped by the primitive table (`Ash.Type.String`,
  # `Ash.Type.UtcDatetime`, …): it never reaches `unknown_module_mapping/2`.
  @spec primitive_module?(module() | nil) :: boolean()
  def primitive_module?(module), do: Map.has_key?(@primitives, module)

  @doc """
  Maps a type module the manifest generator could not classify to a TypeScript
  type, when possible.

  This is the single accept-list for unclassified (`kind: :unknown`) type
  modules, shared by `map_type/3`, `AshTypescript.Codegen.TypeAliases`, and
  the compile-time `AshTypescript.Manifest.Verifiers.VerifyMappableTypes`
  verifier. The first of these that applies:

    1. the `ts_type` of a `scalar` entry in the manifest's `custom_types`
       section;
    2. `typescript_type/0` on the type (or a `type_name` decorated in the
       manifest);
    3. the `ts_type` of a built-in `scalar` entry
       (`AshTypescript.CustomTypes.Builtin`), when the manifest has no
       `scalar` entry for the module (a manifest entry replaces the built-in);
    4. the base type of the manifest's `scalar` entry, else of the built-in's.

  An entry's `ts_type` string is used as given, and its MFA is called as
  `apply(m, f, [constraints | a])` with the node's constraints. The base type
  maps with the entry's constraints, or with the node's when
  `custom_fields?: true` (a member of a declared custom type's definition).
  Entries are read from the configured manifest
  (`AshTypescript.with_manifest/2` applies).

  Options: `:direction` (`:output`, the default, or `:input`) and
  `:custom_fields?` (default `false`).

  This is a scalar's TypeScript, which `map_type/3` renders only when the
  scalar has no alias name (`AshTypescript.Codegen.ScalarAliases`); with one,
  it is the alias's body and every use renders the name.
  """
  @spec unknown_module_mapping(Type.t(), keyword()) :: {:ok, String.t()} | :unsupported
  def unknown_module_mapping(%Type{} = type_info, opts \\ []) do
    case mapping_source(type_info) do
      {:typescript, ts} -> {:ok, ts}
      {:base, entry} -> {:ok, base_mapping(entry, type_info, opts)}
      :unsupported -> :unsupported
    end
  end

  @doc false
  # The base type a scalar `scalar` entry renders `type_info` with (step 4 of
  # `unknown_module_mapping/2`: no `ts_type` or `typescript_type/0` applies),
  # resolved with the entry's constraints; `nil` otherwise. Alias collection
  # declares the aliases that base type references (`UUID` for a
  # `scalar X, :uuid`).
  @spec scalar_base_type(Type.t()) :: Type.t() | nil
  def scalar_base_type(%Type{module: module} = type_info) do
    case not primitive_module?(module) && mapping_source(type_info) do
      {:base, entry} -> AshTypescript.CustomTypes.base_type(entry, type_info.constraints, false)
      _ -> nil
    end
  end

  # `{:typescript, ts}` (steps 1-3), `{:base, entry}` (step 4) or
  # `:unsupported`. A manifest scalar without `ts_type` replaces the built-in.
  defp mapping_source(%Type{module: module} = type_info) do
    declared = scalar_entry(Custom.declared_custom_type(nil, module))
    builtin = scalar_entry(Custom.builtin_custom_type(nil, module))

    cond do
      is_binary(ts = declared && typescript_mapping(declared, type_info)) ->
        {:typescript, ts}

      Introspection.is_custom_type?(module) ->
        {:typescript, Custom.type_name(type_info) || module.typescript_type()}

      declared ->
        {:base, declared}

      is_binary(ts = builtin && typescript_mapping(builtin, type_info)) ->
        {:typescript, ts}

      builtin ->
        {:base, builtin}

      true ->
        :unsupported
    end
  end

  defp scalar_entry(%Scalar{} = entry), do: entry
  defp scalar_entry(_), do: nil

  defp typescript_mapping(%Scalar{} = entry, type_info),
    do: AshTypescript.CustomTypes.mapping(entry, :ts_type, type_info.constraints)

  defp base_mapping(%Scalar{} = entry, type_info, opts) do
    entry
    |> AshTypescript.CustomTypes.base_type(
      type_info.constraints,
      Keyword.get(opts, :custom_fields?, false)
    )
    |> map_type([], Keyword.get(opts, :direction, :output))
  end

  @doc """
  Raises the canonical "unsupported type" error for a type AshTypescript
  cannot map to TypeScript. Accepts a `%Ash.Info.Manifest.Type{}` or a bare
  type module.
  """
  @spec raise_unsupported_type!(Type.t() | atom() | binary()) :: no_return()
  def raise_unsupported_type!(%Type{module: module, name: name, kind: kind}) do
    # Both clauses delegate rather than one calling the other: a self-recursive
    # `no_return()` function makes dialyzer's success-typing fixpoint degenerate
    # into a nested `%Type{module: %Type{module: %Type{}}}` domain, which then
    # reports every honest call site as "will never succeed".
    do_raise_unsupported_type!(module || "#{name} (kind: #{inspect(kind)})")
  end

  def raise_unsupported_type!(type), do: do_raise_unsupported_type!(type)

  @spec do_raise_unsupported_type!(atom() | binary()) :: no_return()
  defp do_raise_unsupported_type!(type) do
    raise """
    unsupported type #{inspect(type)} — AshTypescript cannot map it to a TypeScript type.

    To fix this, either:
      - implement the `typescript_type/0` callback on the type module, or
      - declare it in your manifest module's `custom_types` section: `scalar #{inspect(type)}, :string`
    """
  end

  # Types whose module isn't a direct Ash primitive: an aliased scalar's
  # alias name (`AshTypescript.Codegen.ScalarAliases`), else its TypeScript.
  defp map_unclassified(%Type{} = type_info, opts),
    do: ScalarAliases.name(type_info, Custom.custom_types(nil)) || expand_scalar(type_info, opts)

  @doc false
  # The TypeScript of a type `map_type/3` couldn't map by its kind or module,
  # never its alias: the shared accept-list (scalar entries, custom types,
  # built-ins), then the kind table. It is the body of an aliased scalar's
  # alias, and its rendering when it has none. Genuinely unmappable module
  # types raise. The `VerifyMappableTypes` manifest verifier reports these at
  # compile time with full context, so the raise here is a backstop for paths
  # that bypass the manifest. Options as in `unknown_module_mapping/2`.
  @spec expand_scalar(Type.t(), keyword()) :: String.t()
  def expand_scalar(%Type{} = type_info, opts) do
    case unknown_module_mapping(type_info, opts) do
      {:ok, ts} ->
        ts

      :unsupported ->
        cond do
          (ts = Map.get(@kind_to_ts, type_info.kind)) != nil ->
            ts

          # `TypeResolver.resolve(nil)` and non-atom types yield
          # `kind: :unknown` with no module — there is no module to point the
          # user at, and no-return generic actions legitimately produce this.
          is_nil(type_info.module) ->
            "any"

          true ->
            raise_unsupported_type!(type_info)
        end
    end
  end

  # ─────────────────────────────────────────────────────────────────
  # Type-Specific Handlers
  # ─────────────────────────────────────────────────────────────────

  defp wrap_array(inner_type), do: "Array<#{inner_type}>"

  # An array with `nil_items?: true` takes and returns `null` items; one with
  # `remove_nil_items?: true` takes them (the server drops them) and never
  # returns them.
  defp wrap_array(inner_type, %Type{} = array, direction) do
    if nil_items?(array, direction),
      do: wrap_array("#{inner_type} | null"),
      else: wrap_array(inner_type)
  end

  @doc false
  @spec nil_items?(Type.t(), :input | :output) :: boolean()
  def nil_items?(%Type{constraints: constraints}, direction) do
    constraints = constraints || []

    Keyword.get(constraints, :nil_items?, false) or
      (direction == :input and Keyword.get(constraints, :remove_nil_items?, false))
  end

  defp map_resource(resource, :input), do: Helpers.resource_input_type_name(resource)

  defp map_resource(resource, :output),
    do: "#{Helpers.build_resource_type_name(resource)}ResourceSchema"

  defp map_struct(%Type{} = type_info, direction) do
    cond do
      # Has fields - treat as typed container
      Type.has_fields?(type_info) ->
        case direction do
          :input -> build_field_input_type(type_info)
          :output -> build_map_type(type_info)
        end

      # instance_of pointing to TypedStruct (output only uses this)
      # Note: resource instance_of types are already handled as kind: :resource
      # by the TypeResolver, so they never reach this :struct branch
      type_info.instance_of && direction == :output ->
        build_map_type(type_info)

      # Fallback to untyped map
      true ->
        AshTypescript.untyped_map_type()
    end
  end

  defp map_typed_container(%Type{} = type_info, direction) do
    if Type.get_fields(type_info) == [] do
      AshTypescript.untyped_map_type()
    else
      case direction do
        :input -> build_field_input_type(type_info)
        :output -> build_map_type(type_info)
      end
    end
  end

  defp map_union(%Type{} = union, :input), do: build_union_input_type_from_members(union)
  defp map_union(%Type{} = union, :output), do: build_union_type_from_members(union)

  # Resource / embedded resource members reference their schema; other types
  # (typed structs and maps included) recurse, so their fields are named from
  # the member type's decoration.
  defp map_union_member_from_spec(%Type{kind: kind} = member_type, direction)
       when kind in [:resource, :embedded_resource] do
    map_resource(member_type.resource_module || member_type.module, direction)
  end

  defp map_union_member_from_spec(%Type{} = member_type, direction),
    do: map_type(member_type, [], direction)

  # ─────────────────────────────────────────────────────────────────
  # Type Builders
  # ─────────────────────────────────────────────────────────────────

  defp build_field_input_type(%Type{} = container) do
    custom_fields? = AshRpc.Manifest.Custom.custom_type?(container)

    field_types =
      container
      |> Type.get_fields()
      |> Enum.map_join(", ", fn field ->
        {field_name, field_type_str, allow_nil} =
          extract_field_info_for_input(field, custom_fields?)

        formatted_field_name = ClientNames.type_field(container, field_name)

        optional_marker = if allow_nil, do: "?", else: ""
        null_type = if allow_nil, do: " | null | undefined", else: ""
        "#{formatted_field_name}#{optional_marker}: #{field_type_str}#{null_type}"
      end)

    "{#{field_types}}"
  end

  # Extract field info for input direction from spec fields
  defp extract_field_info_for_input(
         %{name: field_name, type: %Type{} = type, allow_nil?: allow_nil},
         custom_fields?
       ) do
    field_type_str = map_type_info(type, :input, custom_fields?)
    {field_name, field_type_str, allow_nil || false}
  end

  @doc """
  Maps a typed channel publication's decorated `returns` type (from the manifest
  publication) to a TypeScript type for channel event payloads.

  A pushed payload has no field selection, so it maps like a route result
  (`map_route_result_type/1`): typed containers, nested ones and array items
  included, are plain object types without the `__type`/`__primitiveFields`
  metadata RPC output types carry, and aliased types (declared custom types,
  aliased field-bearing NewTypes) reference their alias
  (`AshTypescript.Codegen.CustomTypeAliases`). Field names come from the
  types' decoration, so they match the pushed payload.
  """
  @spec map_channel_payload_type(Type.t()) :: String.t()
  def map_channel_payload_type(%Type{} = type), do: map_plain_output_type(type, false)

  @doc """
  Maps a typed controller route's decorated `returns` type (from the manifest
  route) to a TypeScript type.

  Route handlers send their response body as-is, so typed containers map to
  plain object types without the field-selection metadata RPC output types
  carry, recursing through arrays and nested typed containers, and
  containers without `fields` constraints map to the untyped map type.

  Field names come from each type's decoration (read through
  `Codegen.ClientNames`), so they are the names the runtime sends.
  Aliased types (declared custom types, aliased field-bearing NewTypes)
  reference their alias (`AshTypescript.Codegen.CustomTypeAliases`); other
  named types (NewTypes without an alias, enums) are expanded from the
  manifest: route-only named types are in it.
  Resources and unions are rejected when the manifest compiles: route
  results are plain data.
  """
  @spec map_route_result_type(Type.t()) :: String.t()
  def map_route_result_type(%Type{} = type), do: map_plain_output_type(type, false)

  @doc """
  Maps a type at a plain position: one where the client writes or receives the
  value as data, with no field selection, so typed maps carry no
  `__type`/`__primitiveFields` metadata.

  - `:output`, for action metadata: the `map_route_result_type/1` mapping.
    Typed containers (nested ones and array items included) are plain
    objects with every key present, and aliased types reference their
    alias. Resources and embedded resources are plain objects of their
    public attributes, unions are `{ member: value }` objects (one per
    member), and scalars map as in `map_type/3`.
  - `:input`, for filter operator values, identity and `getBy` values: the
    `map_type/3` input mapping (aliased types reference their input alias).
    ash_rpc formats filter values as input.
  """
  @spec map_plain_type(Type.t(), direction()) :: String.t()
  def map_plain_type(%Type{} = type, :output), do: map_plain_output_type(type, false)
  def map_plain_type(%Type{} = type, :input), do: map_type(type, [], :input)

  @doc """
  An aliased type's plain rendering, from its own fields: the body of its
  alias (`AshTypescript.Codegen.CustomTypeAliases`). Every key is present,
  nullable members are `T | null`, and nested aliased types reference their
  aliases. Scalar members map as at the type's inline uses: with their own
  constraints in a declared custom type's definition, with their `scalar`
  entry's in a NewType's.
  """
  @spec expand_plain(Type.t()) :: String.t()
  def expand_plain(%Type{} = definition) do
    custom_fields? = AshRpc.Manifest.Custom.custom_type?(definition)

    plain_object_type(
      definition,
      Type.get_fields(definition),
      &map_plain_output_type(&1, custom_fields?)
    )
  end

  @doc """
  An aliased type's input rendering, from its own fields: the body of its
  `Input` alias when it differs from `expand_plain/1`. Nullable members are
  optional, and nested aliased types reference their input aliases.
  """
  @spec expand_input(Type.t()) :: String.t()
  def expand_input(%Type{} = definition), do: build_field_input_type(definition)

  @doc """
  An aliased type's schema rendering, from its own fields: the body of its
  `TypedMapSchema` alias, the inline form its schema positions had before the alias.
  Fields carry the `__type`/`__primitiveFields` markers, nested aliased types
  reference their schema aliases and resources their `XResourceSchema`.
  """
  @spec expand_schema(Type.t()) :: String.t()
  def expand_schema(%Type{} = definition), do: map_type(definition, [], :output)

  @doc """
  A schema field holding an array of typed maps, structs or unions whose item
  type is `item_ts_type`: the item type marked with `__array`, inside an
  inline object type, or intersected with an alias name
  (`MoneyTypedMapSchema & { __array: true }`), which is the same type.
  """
  @spec array_field_type(String.t()) :: String.t()
  def array_field_type("{" <> _ = item_ts_type),
    do: "{ __array: true; #{String.slice(item_ts_type, 1..-2//1)} }"

  def array_field_type(item_ts_type), do: "#{item_ts_type} & { __array: true }"

  # `custom_fields?` as in `map_type_info/3`: true for a member of a declared
  # custom type's definition. `seen` holds the resources being expanded, so a
  # recursive embedded resource stops at an untyped map instead of looping. It
  # is a plain map, keyed by resource (dialyzer flags a `MapSet` threaded
  # through this recursion as opaque).
  defp map_plain_output_type(type, custom_fields?, seen \\ %{})

  defp map_plain_output_type(%Type{kind: :type_ref, module: module}, _custom_fields?, seen) do
    definition = Introspection.named_type_definition(module)
    CustomTypeAliases.plain_name(definition) || map_plain_output_type(definition, false, seen)
  end

  defp map_plain_output_type(
         %Type{kind: :array, item_type: item_type} = array,
         custom_fields?,
         seen
       ),
       do: wrap_array(map_plain_output_type(item_type, custom_fields?, seen), array, :output)

  defp map_plain_output_type(%Type{kind: kind} = type_info, _custom_fields?, seen)
       when kind in [:map, :keyword, :tuple, :struct] do
    case Type.get_fields(type_info) do
      [] ->
        AshTypescript.untyped_map_type()

      fields ->
        custom_fields? = AshRpc.Manifest.Custom.custom_type?(type_info)
        plain_object_type(type_info, fields, &map_plain_output_type(&1, custom_fields?, seen))
    end
  end

  # A resource value outside field selection is its public attributes, every
  # key present: the attributes ash_rpc sends for a resource value in
  # metadata (it may also send unloaded calculations and relationships as
  # `null`).
  defp map_plain_output_type(%Type{kind: kind} = type_info, _custom_fields?, seen)
       when kind in [:resource, :embedded_resource] do
    resource = Type.effective_resource(type_info)

    case Map.get(AshTypescript.resource_lookup(), resource) do
      %Ash.Info.Manifest.Resource{} = api_resource ->
        if Map.has_key?(seen, resource) do
          AshTypescript.untyped_map_type()
        else
          seen = Map.put(seen, resource, true)

          field_types =
            api_resource
            |> Ash.Info.Manifest.Resource.fields_by_kind(:attribute)
            |> Enum.map_join(", ", fn field ->
              null_suffix = if field.allow_nil?, do: " | null", else: ""

              "#{ClientNames.resource_field(api_resource, field.name)}: " <>
                map_plain_output_type(field.type, false, seen) <> null_suffix
            end)

          "{#{field_types}}"
        end

      nil ->
        map_type_info(type_info, :output, false)
    end
  end

  # A union value is `{member: value}` with exactly one member key, as sent
  # and as accepted.
  defp map_plain_output_type(%Type{kind: :union} = union, _custom_fields?, seen) do
    (union.members || [])
    |> Enum.map_join(" | ", fn %{name: name, type: type} ->
      "{ #{ClientNames.union_member(union, name)}: #{map_plain_output_type(type, false, seen)} }"
    end)
    |> case do
      "" -> "any"
      objects -> objects
    end
  end

  defp map_plain_output_type(type_info, custom_fields?, _seen),
    do: map_type_info(type_info, :output, custom_fields?)

  # A typed container as a plain object type, with field names taken from the
  # type's decoration (read through `Codegen.ClientNames`), so the generated
  # names are the names the runtime sends.
  defp plain_object_type(%Type{} = type_info, fields, map_field) do
    field_types =
      Enum.map_join(fields, ", ", fn %{name: name, type: field_type, allow_nil?: allow_nil} ->
        null_suffix = if allow_nil, do: " | null", else: ""

        "#{ClientNames.type_field(type_info, name)}: #{map_field.(field_type)}#{null_suffix}"
      end)

    "{#{field_types}}"
  end

  @doc """
  Builds a TypeScript TypedMap type from a decorated typed container (map, keyword,
  tuple or struct type), optionally restricted to the field names in `select`.
  Field names come from the container's decoration.
  """
  @spec build_map_type(Type.t(), [String.t()] | nil) :: String.t()
  def build_map_type(%Type{} = container, select \\ nil) do
    fields = Type.get_fields(container)
    custom_fields? = AshRpc.Manifest.Custom.custom_type?(container)

    selected_fields =
      if select do
        Enum.filter(fields, fn
          {field_name, _} -> to_string(field_name) in select
          %{name: field_name} -> to_string(field_name) in select
        end)
      else
        fields
      end

    field_types =
      selected_fields
      |> Enum.map_join(", ", fn field ->
        {field_name, field_type_str, allow_nil} = extract_field_info(field, custom_fields?)

        formatted_field_name = ClientNames.type_field(container, field_name)

        optional = if allow_nil, do: " | null", else: ""
        "#{formatted_field_name}: #{field_type_str}#{optional}"
      end)

    primitive_fields_union =
      if Enum.empty?(selected_fields) do
        "never"
      else
        primitive_only_fields =
          selected_fields
          |> Enum.filter(fn field ->
            # Only include truly primitive fields, not nested TypedMaps
            !is_nested_typed_map_field?(field)
          end)

        if Enum.empty?(primitive_only_fields) do
          "never"
        else
          primitive_only_fields
          |> Enum.map_join(" | ", fn field ->
            field_name = extract_field_name(field)

            formatted_field_name = ClientNames.type_field(container, field_name)

            "\"#{formatted_field_name}\""
          end)
        end
      end

    "{#{field_types}, __type: \"TypedMap\", __primitiveFields: #{primitive_fields_union}}"
  end

  # Extracts field info from spec field maps.
  #
  # Members that are (arrays of) resources/embedded resources emit the same
  # `{ __type: "Relationship"; ... }` wrapper resource schemas use, so the
  # ComplexFieldSelection/InferFieldValue machinery selects through them with
  # nested field syntax — a bare `Array<XResourceSchema>` matches none of its
  # branches and the field would be unselectable at the type level. Nullability
  # lives inside `__resource` (matching resource schemas); an outer `| null`
  # would break the `extends { __type: "Relationship" }` match.
  defp extract_field_info(
         %{name: field_name, type: %Type{} = type, allow_nil?: allow_nil},
         custom_fields?
       ) do
    case resource_member(type) do
      {resource, array?} ->
        resource_type = map_resource(resource, :output)
        null_suffix = if allow_nil, do: " | null", else: ""
        array_marker = if array?, do: "__array: true; ", else: ""

        wrapper =
          "{ __type: \"Relationship\"; #{array_marker}__resource: #{resource_type}#{null_suffix}; }"

        {field_name, wrapper, false}

      nil ->
        case typed_map_array_item(type) do
          %Type{} = item ->
            item_ts_type = map_type(item, [], :output)
            {field_name, array_field_type(item_ts_type), allow_nil || false}

          nil ->
            {field_name, map_type_info(type, :output, custom_fields?), allow_nil || false}
        end
    end
  end

  # An array of typed maps uses the `{ __array: true; ...TypedMap }` encoding
  # resource schemas use for such attributes (`array_field_type/1`):
  # ComplexFieldSelection and InferFieldValue select into that shape, while a
  # bare `Array<{...}>` matches none of their branches and the member could not
  # be selected at all. The item is returned unresolved, so an aliased item
  # renders as its schema alias.
  defp typed_map_array_item(%Type{kind: :type_ref} = ref),
    do: ref |> ClientNames.resolve_type!() |> typed_map_array_item()

  defp typed_map_array_item(%Type{kind: :array, item_type: %Type{} = item}) do
    case ClientNames.resolve_type!(item) do
      %Type{kind: :map, fields: [_ | _]} -> item
      _ -> nil
    end
  end

  defp typed_map_array_item(_type), do: nil

  # Returns {resource_module, array?} when the (possibly array-wrapped,
  # type_ref-resolved) type is a resource or embedded resource; nil otherwise.
  defp resource_member(%Type{kind: :type_ref, module: mod}),
    do: mod |> ClientNames.named_type!() |> resource_member()

  defp resource_member(%Type{kind: kind} = type)
       when kind in [:resource, :embedded_resource] do
    {type.resource_module || type.module, false}
  end

  defp resource_member(%Type{kind: :array, item_type: %Type{} = item}) do
    case resource_member(item) do
      {resource, _array?} -> {resource, true}
      nil -> nil
    end
  end

  defp resource_member(_type), do: nil

  defp extract_field_name(%{name: field_name}), do: field_name

  defp is_nested_typed_map_field?(%{type: %Type{kind: :type_ref} = ref}),
    do: is_nested_typed_map_field?(%{type: ClientNames.resolve_type!(ref)})

  defp is_nested_typed_map_field?(%{type: %Type{kind: :map, fields: fields}})
       when fields in [nil, []],
       do: false

  defp is_nested_typed_map_field?(%{type: %Type{kind: kind}})
       when kind in [:map, :struct, :keyword, :tuple, :union, :resource, :embedded_resource],
       do: true

  defp is_nested_typed_map_field?(%{type: %Type{kind: :array, item_type: item}})
       when not is_nil(item),
       do: is_nested_typed_map_field?(%{type: item})

  # Legacy format support for raw {name, config} tuples
  defp is_nested_typed_map_field?(_), do: false

  @doc false
  # Builds a union output type from a decorated union `%Ash.Info.Manifest.Type{}`.
  # Member keys are the union's decorated member names. `member_schemas` maps a
  # resource member's name to the schema rendered in place of the resource's
  # own (an array member keeps its array); RestrictedSchema passes them.
  def build_union_type_from_members(%Type{} = union, member_schemas \\ %{}) do
    members = union.members || []

    primitive_fields =
      members
      |> Enum.filter(fn %{type: type} -> is_primitive_union_member?(type) end)
      |> Enum.map(fn %{name: name} -> name end)

    primitive_union = generate_primitive_fields_union(union, primitive_fields)

    member_properties =
      members
      |> Enum.map_join("; ", fn %{name: name, type: type} ->
        formatted_name = ClientNames.union_member(union, name)
        ts_type = union_member_output(type, Map.get(member_schemas, name))

        "#{formatted_name}?: #{ts_type}"
      end)

    case member_properties do
      "" -> "{ __type: \"Union\"; __primitiveFields: #{primitive_union}; }"
      properties -> "{ __type: \"Union\"; __primitiveFields: #{primitive_union}; #{properties}; }"
    end
  end

  defp union_member_output(type, nil), do: map_union_member_from_spec(type, :output)

  defp union_member_output(%Type{kind: :array, item_type: item_type} = array, schema),
    do: wrap_array(union_member_output(item_type, schema), array, :output)

  defp union_member_output(%Type{}, schema), do: schema

  @doc """
  Builds a union input type (discriminated union syntax) from a decorated union
  `%Ash.Info.Manifest.Type{}`. Member keys are the union's decorated member names.
  `keep?` selects the members to render (every member by default).
  """
  def build_union_input_type_from_members(%Type{} = union, keep? \\ fn _member -> true end) do
    member_objects =
      (union.members || [])
      |> Enum.filter(keep?)
      |> Enum.map_join(" | ", fn %{name: name, type: type} ->
        formatted_name = ClientNames.union_member(union, name)
        ts_type = map_union_member_from_spec(type, :input)

        "{ #{formatted_name}: #{ts_type} }"
      end)

    case member_objects do
      "" -> "any"
      objects -> objects
    end
  end

  # ─────────────────────────────────────────────────────────────────
  # Union Primitive Detection (Consolidated)
  # ─────────────────────────────────────────────────────────────────

  @doc """
  Determines if a union member is a "primitive" (no selectable fields).
  """
  def is_primitive_union_member?(%Ash.Info.Manifest.Type{kind: :type_ref} = type_info),
    do: type_info |> ClientNames.resolve_type!() |> is_primitive_union_member?()

  def is_primitive_union_member?(%Ash.Info.Manifest.Type{} = type_info) do
    case type_info.kind do
      kind when kind in [:embedded_resource, :resource, :union] -> false
      :struct -> !(type_info.instance_of || has_type_fields?(type_info))
      kind when kind in [:map, :keyword, :tuple] -> !has_type_fields?(type_info)
      _ -> true
    end
  end

  @doc """
  Generates a TypeScript union of a union's primitive member names, named from
  the union's decoration.
  """
  def generate_primitive_fields_union(%Type{}, []), do: "never"

  def generate_primitive_fields_union(%Type{} = union, member_names) do
    Enum.map_join(member_names, " | ", &"\"#{ClientNames.union_member(union, &1)}\"")
  end

  # ─────────────────────────────────────────────────────────────────
  # Resource Type Builder
  # ─────────────────────────────────────────────────────────────────

  # ─────────────────────────────────────────────────────────────────
  # Helpers
  # ─────────────────────────────────────────────────────────────────

  defp map_enum_from_type(%Ash.Info.Manifest.Type{values: values})
       when is_list(values) and values != [] do
    values
    |> Enum.sort_by(&to_string/1)
    |> Enum.map_join(" | ", &"\"#{to_string(&1)}\"")
  end

  defp map_enum_from_type(_), do: "string"

  defp has_type_fields?(%Ash.Info.Manifest.Type{fields: fields})
       when is_list(fields) and fields != [],
       do: true

  defp has_type_fields?(%Ash.Info.Manifest.Type{}), do: false
end
