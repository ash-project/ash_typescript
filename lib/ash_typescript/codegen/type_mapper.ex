# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Codegen.TypeMapper do
  @moduledoc """
  Maps Ash types to TypeScript types using unified type-driven dispatch.

  This module provides a unified approach to type mapping with a single core
  dispatcher (`map_type/3`) that handles both input and output directions.
  """

  alias Ash.Info.Manifest.Type
  alias AshTypescript.Codegen.Helpers
  alias AshTypescript.TypeSystem.CustomTypeFields
  alias AshTypescript.TypeSystem.Introspection

  import AshTypescript.Helpers, only: [format_mapped_output_field: 2]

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
  - `type` - The Ash type (atom, tuple, or map with :type/:constraints)
  - `constraints` - Type constraints
  - `direction` - :input or :output

  ## Returns
  A TypeScript type string.
  """
  @spec map_type(atom() | tuple() | Ash.Info.Manifest.Type.t(), keyword(), direction()) ::
          String.t()
  def map_type(type, constraints, direction), do: map_type(type, constraints, direction, [])

  @doc """
  `map_type/3` with options:

  - `custom_type_fields: false` leaves the `__customTypeFields` marker
    (`custom_type_fields_marker/1`) out of typed map and union literals, for
    positions without field selection (filter types, route results, channel
    payloads).
  """
  @spec map_type(
          atom() | tuple() | Ash.Info.Manifest.Type.t(),
          keyword(),
          direction(),
          keyword()
        ) :: String.t()
  def map_type(type, constraints, direction, opts)

  # Nil type
  def map_type(nil, _constraints, _direction, _opts), do: "null"

  # ── %Ash.Info.Manifest.Type{} dispatch ──────────────────────────────────
  # Eliminates unwrap_new_type + cond cascade when pre-resolved types
  # are available (e.g., from ResourceBuilder or persisted Resource specs).
  def map_type(%Ash.Info.Manifest.Type{} = type_info, _constraints, direction, opts) do
    case type_info.kind do
      :type_ref ->
        # Resolve the named type module to its full definition and re-dispatch
        full_type = Introspection.named_type_definition(type_info.module)
        map_type(full_type, [], direction, opts)

      :array ->
        inner_ts = map_type(type_info.item_type, [], direction, opts)
        wrap_array(inner_ts)

      kind when kind in [:resource, :embedded_resource] ->
        resource = type_info.resource_module || type_info.module
        map_resource(resource, direction)

      :enum ->
        map_enum_from_type(type_info)

      :union ->
        map_union(type_info, direction, opts)

      :struct ->
        map_struct(type_info, direction, opts)

      kind when kind in [:map, :keyword, :tuple] ->
        map_typed_container(type_info, direction, opts)

      _ ->
        # For primitive kinds: check module lookup, then the shared
        # unknown-module accept-list, then the kind table.
        case Map.get(@primitives, type_info.module) do
          nil -> map_unclassified(type_info)
          ts -> ts
        end
    end
  end

  # Aggregate kind atoms (e.g., :count, :sum) are not real Ash types
  # and are not handled by TypeResolver. Handle them directly.
  def map_type(type, _constraints, _direction, _opts)
      when is_atom(type) and is_map_key(@aggregate_kinds, type) do
    Map.get(@aggregate_kinds, type)
  end

  # :map atom (Ecto shorthand, not Ash.Type.Map) is not handled by TypeResolver.
  def map_type(:map, _constraints, _direction, _opts), do: AshTypescript.untyped_map_type()

  def map_type(type, constraints, direction, opts) do
    # Build an %Ash.Info.Manifest.Type{} from raw Ash types for backward compatibility
    type_info = Ash.Info.Manifest.Generator.TypeResolver.resolve(type, constraints)
    map_type(type_info, constraints, direction, opts)
  end

  @doc """
  Maps a type module the manifest generator could not classify to a TypeScript
  type, when possible.

  This is the single accept-list for unclassified (`kind: :unknown`) type
  modules, shared by `map_type/3`, `AshTypescript.Codegen.TypeAliases`, and
  the compile-time `AshTypescript.Manifest.Verifiers.VerifyMappableTypes`
  verifier: custom types implementing `typescript_type_name/0` (or decorated
  with a `type_name` in the manifest), `type_mapping_overrides` config
  entries, and known third-party types with bespoke aliases.
  """
  @spec unknown_module_mapping(Type.t()) :: {:ok, String.t()} | :unsupported
  def unknown_module_mapping(%Type{module: module} = type_info) do
    cond do
      is_atom(module) and not is_nil(module) and Introspection.is_custom_type?(module) ->
        {:ok, AshTypescript.Manifest.Custom.type_name(type_info) || module.typescript_type_name()}

      (override = get_type_mapping_override(module)) != nil ->
        {:ok, override}

      # Third-party Ash types with bespoke TypeScript aliases. These modules
      # don't implement `typescript_type_name/0`, so they aren't caught by the
      # custom-type branch above.
      module == AshMoney.Types.Money ->
        {:ok, "Money"}

      module == AshPostgres.Ltree ->
        {:ok, map_ltree(type_info.constraints || [])}

      module == AshDoubleEntry.ULID ->
        {:ok, "ULID"}

      true ->
        :unsupported
    end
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
      - implement the `typescript_type_name/0` callback on the type module, or
      - add an entry to `config :ash_typescript, type_mapping_overrides: [{#{inspect(type)}, "<ts type>"}]`
    """
  end

  # Types whose module isn't a direct Ash primitive: the shared accept-list
  # (custom types, overrides, third-party types), then the kind table.
  # Genuinely unmappable module types raise. The `VerifyMappableTypes`
  # manifest verifier reports these at compile time with full context, so the
  # raise here is a backstop for paths that bypass the manifest.
  defp map_unclassified(%Type{} = type_info) do
    case unknown_module_mapping(type_info) do
      {:ok, ts} ->
        ts

      :unsupported ->
        cond do
          (ts = Map.get(@kind_to_ts, type_info.kind)) != nil ->
            ts

          type_info.kind == :atom ->
            case Keyword.get(type_info.constraints || [], :one_of) do
              nil ->
                "string"

              values ->
                values
                |> Enum.sort_by(&to_string/1)
                |> Enum.map_join(" | ", &"\"#{to_string(&1)}\"")
            end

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

  # AshPostgres.Ltree maps to a string[] when `escape?` is set, otherwise to the
  # flexible `string | string[]` alias.
  defp map_ltree(constraints) do
    if Keyword.get(constraints, :escape?, false) do
      "AshPostgresLtreeArray"
    else
      "AshPostgresLtreeFlexible"
    end
  end

  defp map_resource(resource, direction) do
    resource_name = Helpers.build_resource_type_name(resource)
    suffix = type_suffix(direction)
    "#{resource_name}#{suffix}"
  end

  defp type_suffix(:input), do: "InputSchema"
  defp type_suffix(:output), do: "ResourceSchema"

  defp map_struct(%Type{} = type_info, direction, opts) do
    fields = Type.get_fields(type_info)
    # Use instance_of (not effective_module) — we only want the explicit
    # TypedStruct/NewType backing module, not the generic Ash.Type.Struct module.
    inst = type_info.instance_of
    field_name_mappings = get_field_name_mappings_from_module(inst)

    cond do
      # Has fields - treat as typed container
      fields != [] ->
        case direction do
          :input -> build_field_input_type(fields, field_name_mappings)
          :output -> build_map_type(fields, nil, field_name_mappings, opts)
        end

      # instance_of pointing to TypedStruct (output only uses this)
      # Note: resource instance_of types are already handled as kind: :resource
      # by the TypeResolver, so they never reach this :struct branch
      inst && direction == :output ->
        build_map_type([], nil, field_name_mappings, opts)

      # Fallback to untyped map
      true ->
        AshTypescript.untyped_map_type()
    end
  end

  defp map_typed_container(%Type{} = type_info, direction, opts) do
    fields = Type.get_fields(type_info)

    if fields == [] do
      AshTypescript.untyped_map_type()
    else
      inst = Type.effective_module(type_info)
      field_name_mappings = get_field_name_mappings_from_module(inst)

      case direction do
        :input -> build_field_input_type(fields, field_name_mappings)
        :output -> build_map_type(fields, nil, field_name_mappings, opts)
      end
    end
  end

  defp map_union(%Type{} = type_info, direction, opts) do
    build_union_type_for_direction_from_members(type_info.members || [], direction, opts)
  end

  defp build_union_type_for_direction_from_members(members, :input, _opts),
    do: build_union_input_type_from_members(members)

  defp build_union_type_for_direction_from_members(members, :output, opts),
    do: build_union_type_from_members(members, opts)

  defp map_union_member_from_spec(%Type{} = member_type, direction, opts) do
    cond do
      # Struct with instance_of and fields (TypedStruct)
      member_type.kind == :struct and member_type.instance_of != nil and
          Type.has_fields?(member_type) ->
        resource_name = Helpers.build_resource_type_name(member_type.instance_of)

        case direction do
          :input -> map_type(member_type, [], :input)
          :output -> "#{resource_name}TypedStructFieldSelection"
        end

      # Resource / embedded resource
      member_type.kind in [:resource, :embedded_resource] ->
        resource = member_type.resource_module || member_type.module
        map_resource(resource, direction)

      # Other types - recurse
      true ->
        map_type(member_type, [], direction, opts)
    end
  end

  # ─────────────────────────────────────────────────────────────────
  # Type Builders
  # ─────────────────────────────────────────────────────────────────

  defp build_field_input_type(fields, field_name_mappings) do
    field_types =
      fields
      |> Enum.map_join(", ", fn field ->
        {field_name, field_type_str, allow_nil} = extract_field_info_for_input(field)

        formatted_field_name = format_mapped_output_field(field_name, field_name_mappings)

        optional_marker = if allow_nil, do: "?", else: ""
        null_type = if allow_nil, do: " | null", else: ""
        "#{formatted_field_name}#{optional_marker}: #{field_type_str}#{null_type}"
      end)

    "{#{field_types}}"
  end

  # Extract field info for input direction from spec fields
  defp extract_field_info_for_input(%{
         name: field_name,
         type: %Type{} = type,
         allow_nil?: allow_nil
       }) do
    field_type_str = map_type(type, [], :input)
    {field_name, field_type_str, allow_nil || false}
  end

  defp get_field_name_mappings_from_module(nil), do: nil

  defp get_field_name_mappings_from_module(module) when is_atom(module) do
    if Code.ensure_loaded?(module) and function_exported?(module, :typescript_field_names, 0) do
      module.typescript_field_names()
    else
      nil
    end
  end

  @doc """
  Maps an Ash type to a TypeScript type for channel event payloads.

  Like `map_type/3` with `:output` direction, but typed containers (maps/structs
  with `:fields` constraint) generate plain object types without the
  `__type`/`__primitiveFields` metadata that the RPC field-selection system needs.
  """
  @spec map_channel_payload_type(atom() | tuple(), keyword()) :: String.t()
  def map_channel_payload_type(type, constraints) do
    {unwrapped_type, full_constraints} =
      Ash.Info.Manifest.Generator.TypeResolver.unwrap_new_type(type, constraints)

    cond do
      unwrapped_type in [Ash.Type.Map, Ash.Type.Keyword, Ash.Type.Tuple] ->
        fields = Keyword.get(full_constraints, :fields, [])

        if fields == [] do
          AshTypescript.untyped_map_type()
        else
          instance_of = Keyword.get(full_constraints, :instance_of)
          field_name_mappings = get_field_name_mappings_from_module(instance_of)
          build_plain_map_type(fields, field_name_mappings)
        end

      unwrapped_type == Ash.Type.Struct ->
        fields = Keyword.get(full_constraints, :fields)

        if fields do
          instance_of = Keyword.get(full_constraints, :instance_of)
          field_name_mappings = get_field_name_mappings_from_module(instance_of)
          build_plain_map_type(fields, field_name_mappings)
        else
          map_type(type, constraints, :output, custom_type_fields: false)
        end

      true ->
        map_type(type, constraints, :output, custom_type_fields: false)
    end
  end

  @doc """
  Maps a typed controller route's `returns` type to a TypeScript type.

  Route handlers send their response body as-is, so — like channel payloads —
  typed containers map to plain object types without the field-selection
  metadata RPC output types carry, and containers without `fields` constraints
  map to the untyped map type. Unlike `map_channel_payload_type/2`, this
  recurses through arrays and nested typed containers.

  Named types (NewTypes, enums) are expanded in place rather than looked up in
  the manifest, since a type used only by a route is not reachable from RPC.
  Resources and unions are rejected at compile time by
  `AshTypescript.TypedController.Transformers.FoldArgumentConstraints`.
  """
  @spec map_route_result_type(atom() | tuple(), keyword()) :: String.t()
  def map_route_result_type(type, constraints) do
    type
    |> Ash.Info.Manifest.Generator.TypeResolver.resolve(constraints)
    |> map_plain_output_type()
  end

  defp map_plain_output_type(%Type{kind: :type_ref, module: module}) do
    module
    |> Ash.Info.Manifest.Generator.TypeResolver.resolve_definition()
    |> map_plain_output_type()
  end

  defp map_plain_output_type(%Type{kind: :array, item_type: item_type}),
    do: wrap_array(map_plain_output_type(item_type))

  defp map_plain_output_type(%Type{kind: kind} = type_info)
       when kind in [:map, :keyword, :tuple, :struct] do
    case Type.get_fields(type_info) do
      [] ->
        AshTypescript.untyped_map_type()

      fields ->
        # Mirrors map_struct/map_typed_container: structs only take name
        # mappings from an explicit instance_of module.
        field_name_mappings =
          if kind == :struct,
            do: get_field_name_mappings_from_module(type_info.instance_of),
            else: get_field_name_mappings_from_module(Type.effective_module(type_info))

        field_types =
          Enum.map_join(fields, ", ", fn %{name: name, type: field_type, allow_nil?: allow_nil} ->
            null_suffix = if allow_nil, do: " | null", else: ""

            "#{format_mapped_output_field(name, field_name_mappings)}: " <>
              "#{map_plain_output_type(field_type)}#{null_suffix}"
          end)

        "{#{field_types}}"
    end
  end

  defp map_plain_output_type(type_info),
    do: map_type(type_info, [], :output, custom_type_fields: false)

  defp build_plain_map_type(fields, field_name_mappings) do
    field_types =
      fields
      |> Enum.map_join(", ", fn {field_name, field_config} ->
        field_type =
          map_type(
            field_config[:type],
            field_config[:constraints] || [],
            :output,
            custom_type_fields: false
          )

        formatted_field_name = format_mapped_output_field(field_name, field_name_mappings)

        allow_nil = Keyword.get(field_config, :allow_nil?, true)
        optional = if allow_nil, do: " | null", else: ""
        "#{formatted_field_name}: #{field_type}#{optional}"
      end)

    "{#{field_types}}"
  end

  @doc """
  Builds a TypeScript map type with optional field filtering and name mapping.
  """
  def build_map_type(fields, select \\ nil, field_name_mappings \\ nil, opts \\ []) do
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
        {field_name, field_type_str, allow_nil} = extract_field_info(field, opts)

        formatted_field_name = format_mapped_output_field(field_name, field_name_mappings)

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

            formatted_field_name = format_mapped_output_field(field_name, field_name_mappings)

            "\"#{formatted_field_name}\""
          end)
        end
      end

    custom_type_fields =
      for %{name: field_name, type: %Type{} = type} <- selected_fields do
        {format_mapped_output_field(field_name, field_name_mappings), type}
      end
      |> custom_type_fields_marker(opts)
      |> case do
        nil -> ""
        marker -> ", __customTypeFields: #{marker}"
      end

    "{#{field_types}, __type: \"TypedMap\", __primitiveFields: #{primitive_fields_union}#{custom_type_fields}}"
  end

  @doc """
  The `__customTypeFields` marker of a schema or literal: for each entry
  (`{client_key, %Ash.Info.Manifest.Type{}}`) whose type is a custom type with
  declared fields, or an array of one
  (`AshTypescript.TypeSystem.CustomTypeFields.declared_or_array?/1`), its
  key and the object type of its sub-fields by client name, nullable as
  declared: `{ price: { currency: string; amount: Decimal } }`. `nil` when
  no entry is declared.
  """
  @spec custom_type_fields_marker([{String.t(), Type.t()}]) :: String.t() | nil
  def custom_type_fields_marker(entries) do
    case Enum.filter(entries, fn {_key, type} -> CustomTypeFields.declared_or_array?(type) end) do
      [] ->
        nil

      declared ->
        members =
          Enum.map_join(declared, "; ", fn {key, type} ->
            "#{key}: #{custom_type_subfields(CustomTypeFields.fields_of(type))}"
          end)

        "{ #{members} }"
    end
  end

  defp custom_type_fields_marker(entries, opts) do
    if Keyword.get(opts, :custom_type_fields, true), do: custom_type_fields_marker(entries)
  end

  @doc """
  The object type of declared fields
  (`AshTypescript.TypeSystem.CustomTypeFields.fields/1`) by client name,
  nullable as declared: `{ currency: string; amount: Decimal }`.
  """
  @spec custom_type_subfields([CustomTypeFields.field()]) :: String.t()
  def custom_type_subfields(fields) do
    formatter = AshTypescript.Rpc.output_field_formatter()

    sub_fields =
      Enum.map_join(fields, "; ", fn field ->
        null_suffix = if field.allow_nil?, do: " | null", else: ""

        "#{CustomTypeFields.client_name(field, formatter)}: " <>
          "#{map_type(field.type, [], :output)}#{null_suffix}"
      end)

    "{ #{sub_fields} }"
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
  defp extract_field_info(%{name: field_name, type: %Type{} = type, allow_nil?: allow_nil}, opts) do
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
            inner_content = item |> map_type([], :output, opts) |> String.slice(1..-2//1)
            {field_name, "{ __array: true; #{inner_content} }", allow_nil || false}

          nil ->
            {field_name, map_type(type, [], :output, opts), allow_nil || false}
        end
    end
  end

  # An array of typed maps uses the `{ __array: true; ...TypedMap }` encoding
  # resource schemas use for such attributes: ComplexFieldSelection and
  # InferFieldValue select into that shape, while a bare `Array<{...}>` matches
  # none of their branches and the member could not be selected at all.
  defp typed_map_array_item(%Type{kind: :type_ref} = ref),
    do: ref |> resolve_type_ref() |> typed_map_array_item()

  defp typed_map_array_item(%Type{kind: :array, item_type: %Type{} = item}) do
    case resolve_type_ref(item) do
      %Type{kind: :map, fields: [_ | _]} = typed_map -> typed_map
      _ -> nil
    end
  end

  defp typed_map_array_item(_type), do: nil

  defp resolve_type_ref(%Type{kind: :type_ref, module: mod}),
    do: Ash.Info.Manifest.get_type!(AshTypescript.type_lookup(), mod)

  defp resolve_type_ref(type), do: type

  # Returns {resource_module, array?} when the (possibly array-wrapped,
  # type_ref-resolved) type is a resource or embedded resource; nil otherwise.
  defp resource_member(%Type{kind: :type_ref, module: mod}) do
    resource_member(Ash.Info.Manifest.get_type!(AshTypescript.type_lookup(), mod))
  end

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

  defp is_nested_typed_map_field?(%{type: %Type{kind: :type_ref} = ref}) do
    full = Ash.Info.Manifest.get_type!(AshTypescript.type_lookup(), ref.module)
    is_nested_typed_map_field?(%{type: full})
  end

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

  @doc """
  Builds a union output type from spec members (list of `%{name, type}` maps).
  """
  def build_union_type_from_members(members, opts \\ []) do
    primitive_fields =
      members
      |> Enum.filter(fn %{type: type} -> is_primitive_union_member?(type) end)
      |> Enum.map(fn %{name: name} -> name end)

    primitive_union = generate_primitive_fields_union(primitive_fields)

    formatted_name = fn name ->
      AshTypescript.FieldFormatter.format_field_name(
        name,
        AshTypescript.Rpc.output_field_formatter()
      )
    end

    member_properties =
      members
      |> Enum.map_join("; ", fn %{name: name, type: type} ->
        ts_type = map_union_member_from_spec(type, :output, opts)

        "#{formatted_name.(name)}?: #{ts_type}"
      end)

    metadata =
      members
      |> Enum.map(&{formatted_name.(&1.name), &1.type})
      |> custom_type_fields_marker(opts)
      |> case do
        nil -> "__primitiveFields: #{primitive_union};"
        marker -> "__primitiveFields: #{primitive_union}; __customTypeFields: #{marker};"
      end

    case member_properties do
      "" -> "{ __type: \"Union\"; #{metadata} }"
      properties -> "{ __type: \"Union\"; #{metadata} #{properties}; }"
    end
  end

  @doc """
  Builds a union input type from spec members (discriminated union syntax).
  """
  def build_union_input_type_from_members(members) do
    member_objects =
      members
      |> Enum.map_join(" | ", fn %{name: name, type: type} ->
        formatted_name =
          AshTypescript.FieldFormatter.format_field_name(
            name,
            AshTypescript.Rpc.output_field_formatter()
          )

        ts_type = map_union_member_from_spec(type, :input, [])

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
  def is_primitive_union_member?(%Ash.Info.Manifest.Type{kind: :type_ref} = type_info) do
    full_type = Ash.Info.Manifest.get_type!(AshTypescript.type_lookup(), type_info.module)
    is_primitive_union_member?(full_type)
  end

  def is_primitive_union_member?(%Ash.Info.Manifest.Type{} = type_info) do
    case type_info.kind do
      kind when kind in [:embedded_resource, :resource, :union] -> false
      :struct -> !(type_info.instance_of || has_type_fields?(type_info))
      kind when kind in [:map, :keyword, :tuple] -> !has_type_fields?(type_info)
      _ -> true
    end
  end

  @doc """
  Generates a TypeScript union of primitive field names.
  """
  def generate_primitive_fields_union(fields) do
    if Enum.empty?(fields) do
      "never"
    else
      fields
      |> Enum.map_join(
        " | ",
        fn field_name ->
          formatted =
            AshTypescript.FieldFormatter.format_field_name(
              field_name,
              AshTypescript.Rpc.output_field_formatter()
            )

          "\"#{formatted}\""
        end
      )
    end
  end

  # ─────────────────────────────────────────────────────────────────
  # Resource Type Builder
  # ─────────────────────────────────────────────────────────────────

  # ─────────────────────────────────────────────────────────────────
  # Helpers
  # ─────────────────────────────────────────────────────────────────

  defp get_type_mapping_override(type) when is_atom(type) do
    type_mapping_overrides = AshTypescript.type_mapping_overrides()

    case List.keyfind(type_mapping_overrides, type, 0) do
      {^type, ts_type} -> ts_type
      nil -> nil
    end
  end

  defp get_type_mapping_override(_type), do: nil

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
