# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.ValueFormatter do
  @moduledoc """
  Unified value formatting for RPC input/output.

  Traverses composite values recursively, applying field name mappings
  and type-aware formatting at each level. All type dispatch uses
  `%Ash.Info.Manifest.Type{}` exclusively — no raw Ash type atoms or
  `{:array, _}` tuples.

  ## Key Design Principle

  The "parent resource" is never needed because each type is self-describing.
  When we recurse into a nested value, we pass the sub-field's
  `%Ash.Info.Manifest.Type{}` which contains all type information needed.
  """

  alias Ash.Info.Manifest.Type
  alias AshTypescript.FieldFormatter
  alias AshTypescript.Helpers
  alias AshTypescript.Manifest.Custom
  alias AshTypescript.Rpc.SelectedFields
  alias AshTypescript.TypeSystem.Introspection

  @type direction :: :input | :output

  @doc """
  Formats a value based on its type.

  ## Parameters
  - `value` - The value to format
  - `type` - An `%Ash.Info.Manifest.Type{}`, `%Ash.Info.Manifest.Field{}`, `%Ash.Info.Manifest.Relationship{}`, or nil
  - `constraints` - Unused (kept for backward compatibility at call sites)
  - `formatter` - The field formatter configuration (`:camel_case`, `:snake_case`, etc.)
  - `direction` - `:input` (client→internal) or `:output` (internal→client)
  - `resource_lookups` - Pre-computed resource lookup map
  """
  @spec format(
          term(),
          Ash.Info.Manifest.Type.t()
          | Ash.Info.Manifest.Field.t()
          | Ash.Info.Manifest.Relationship.t()
          | nil,
          keyword(),
          atom(),
          direction(),
          map() | nil,
          map()
        ) :: term()
  def format(
        value,
        type,
        constraints,
        formatter,
        direction,
        resource_lookups \\ nil,
        _type_index \\ %{}
      )

  def format(nil, _type, _constraints, _formatter, _direction, _lookups, _ti), do: nil
  def format(value, nil, _constraints, _formatter, _direction, _lookups, _ti), do: value

  # %Ash.Info.Manifest.Field{} — extract type and delegate
  def format(
        value,
        %Ash.Info.Manifest.Field{type: type},
        _constraints,
        formatter,
        direction,
        lookups,
        ti
      ) do
    format(value, type, [], formatter, direction, lookups, ti)
  end

  # Nested relationship pagination (output only): the value is the page map
  # produced by ResultProcessor.build_page_map/2 in the relationship position.
  # Dispatch is type-driven (Relationship + page-map shape), never heuristic
  # sniffing of arbitrary user maps.
  def format(
        %{type: page_type, results: results} = page_map,
        %Ash.Info.Manifest.Relationship{destination: dest, cardinality: :many},
        _constraints,
        formatter,
        :output = direction,
        lookups,
        _ti
      )
      when page_type in [:offset, :keyset] and not is_struct(page_map) do
    Enum.into(page_map, %{}, fn
      {:results, _} ->
        {FieldFormatter.format_field_name(:results, formatter),
         Enum.map(results, &format_resource(&1, dest, formatter, direction, lookups))}

      {key, value} ->
        {FieldFormatter.format_field_name(key, formatter), value}
    end)
  end

  # %Ash.Info.Manifest.Relationship{} — format as resource
  def format(
        value,
        %Ash.Info.Manifest.Relationship{destination: dest, cardinality: :many},
        _constraints,
        formatter,
        direction,
        lookups,
        _ti
      ) do
    if is_list(value) do
      Enum.map(value, &format_resource(&1, dest, formatter, direction, lookups))
    else
      value
    end
  end

  def format(
        value,
        %Ash.Info.Manifest.Relationship{destination: dest},
        _constraints,
        formatter,
        direction,
        lookups,
        _ti
      ) do
    format_resource(value, dest, formatter, direction, lookups)
  end

  # A custom type selected by sub-field: ResultProcessor already keyed and
  # converted the selected fields as 0.20 returns them (see SelectedFields).
  def format(
        %SelectedFields{values: values},
        %Ash.Info.Manifest.Type{},
        _constraints,
        _formatter,
        _direction,
        _resource_lookups,
        _type_index
      ),
      do: values

  # %Ash.Info.Manifest.Type{} — primary dispatch, all type info is in the struct
  def format(
        value,
        %Ash.Info.Manifest.Type{} = type_info,
        _constraints,
        formatter,
        direction,
        resource_lookups,
        _type_index
      ) do
    inst = Type.effective_module(type_info)

    case type_info.kind do
      :type_ref ->
        full_type = Introspection.named_type_definition(type_info.module)
        format(value, full_type, [], formatter, direction, resource_lookups)

      :array ->
        if is_list(value) do
          Enum.map(value, fn item ->
            format(item, type_info.item_type, [], formatter, direction, resource_lookups)
          end)
        else
          value
        end

      kind when kind in [:resource, :embedded_resource] ->
        resource = Type.effective_resource(type_info)
        format_resource(value, resource, formatter, direction, resource_lookups)

      :union ->
        format_union(value, type_info, formatter, direction, resource_lookups)

      :tuple ->
        format_tuple(value, type_info, formatter, direction, resource_lookups)

      :keyword ->
        format_keyword(value, type_info, formatter, direction, resource_lookups)

      kind when kind in [:struct, :map] ->
        cond do
          inst && is_atom(inst) && Helpers.ash_resource?(inst) ->
            format_resource(value, inst, formatter, direction, resource_lookups)

          Helpers.has_typescript_field_names?(inst) ->
            format_typed_struct(value, type_info, formatter, direction, resource_lookups)

          Type.has_fields?(type_info) ->
            format_typed_map(value, type_info, formatter, direction, resource_lookups)

          true ->
            value
        end

      _ ->
        cond do
          type_info.module == Ash.Type.Vector ->
            format_vector(value)

          is_custom_type_with_map_storage?(type_info.module) && is_map(value) &&
              not is_struct(value) ->
            format_map_keys_only(value, formatter, direction)

          true ->
            format_scalar(value, direction)
        end
    end
  end

  # Raw Ash type atoms — resolve to %Ash.Info.Manifest.Type{} and dispatch
  def format(value, type, constraints, formatter, direction, resource_lookups, ti)
      when is_atom(type) and not is_nil(type) do
    resolved = Ash.Info.Manifest.Generator.TypeResolver.resolve(type, constraints)
    format(value, resolved, [], formatter, direction, resource_lookups, ti)
  end

  # {:array, inner_type} tuple form — resolve to %Ash.Info.Manifest.Type{}
  def format(value, {:array, inner_type}, constraints, formatter, direction, resource_lookups, ti) do
    resolved = Ash.Info.Manifest.Generator.TypeResolver.resolve({:array, inner_type}, constraints)
    format(value, resolved, [], formatter, direction, resource_lookups, ti)
  end

  # Catch-all for any unrecognized type — return value unchanged.
  def format(value, _type, _constraints, _formatter, _direction, _resource_lookups, _type_index) do
    value
  end

  # Scalar structs (`%Duration{}`, `%DateTime{}`, `%Decimal{}`, ...) only reach
  # the formatter on output paths that skip the RPC result processor (typed
  # channel payloads, typed controller results). Normalize them exactly as
  # `ResultProcessor` does, so the wire format matches RPC and serializers
  # without an encoder for them (`Duration` has no `Jason.Encoder`) don't
  # crash. Any other struct (e.g. under `:term`) is left to its own encoder,
  # which may deliberately hide fields.
  @scalar_structs [DateTime, Date, Time, NaiveDateTime, Duration, Decimal, Ash.CiString]

  defp format_scalar(%module{} = value, :output) when module in @scalar_structs,
    do: AshTypescript.Rpc.ResultProcessor.normalize_value_for_json(value)

  defp format_scalar(value, _direction), do: value

  defp is_custom_type_with_map_storage?(module) when is_atom(module) do
    Ash.Type.ash_type?(module) and
      Ash.Type.storage_type(module) == :map and
      not Ash.Type.builtin?(module)
  rescue
    _ -> false
  end

  defp format_map_keys_only(map, formatter, :output) when is_map(map) do
    Enum.into(map, %{}, fn {key, value} ->
      string_key = FieldFormatter.format_field_name(key, formatter)

      formatted_value =
        case value do
          nested_map when is_map(nested_map) and not is_struct(nested_map) ->
            format_map_keys_only(nested_map, formatter, :output)

          list when is_list(list) ->
            Enum.map(list, fn item ->
              if is_map(item) and not is_struct(item) do
                format_map_keys_only(item, formatter, :output)
              else
                item
              end
            end)

          other ->
            other
        end

      {string_key, formatted_value}
    end)
  end

  defp format_map_keys_only(map, formatter, :input) when is_map(map) do
    Enum.into(map, %{}, fn {key, value} ->
      internal_key = FieldFormatter.parse_input_field(key, formatter)

      formatted_value =
        case value do
          nested_map when is_map(nested_map) and not is_struct(nested_map) ->
            format_map_keys_only(nested_map, formatter, :input)

          list when is_list(list) ->
            Enum.map(list, fn item ->
              if is_map(item) and not is_struct(item) do
                format_map_keys_only(item, formatter, :input)
              else
                item
              end
            end)

          other ->
            other
        end

      {internal_key, formatted_value}
    end)
  end

  defp format_map_keys_only(value, _formatter, _direction), do: value

  # ---------------------------------------------------------------------------
  # Resource Handler
  # ---------------------------------------------------------------------------

  # `%Ash.Vector{}` keeps its floats in a packed binary, which is not
  # JSON-encodable, while generated TypeScript types a vector as `AshVector`
  # (`number[]`) — so the wire format has to be a plain list. Result extraction
  # already ran `Map.from_struct/1` by the time formatting runs, hence the second
  # clause; `from_binary/1` recovers the dimensions from the binary header.
  # Inbound values arrive as lists and fall through untouched, since
  # `Ash.Type.Vector.cast_input/2` accepts a list.
  defp format_vector(%Ash.Vector{} = vector), do: Ash.Vector.to_list(vector)

  defp format_vector(%{data: data}) when is_binary(data) do
    data |> Ash.Vector.from_binary() |> Ash.Vector.to_list()
  end

  defp format_vector(other), do: other

  defp format_resource(value, resource, formatter, direction, resource_lookups)

  defp format_resource(value, resource, formatter, direction, resource_lookups)
       when is_map(value) and not is_struct(value) do
    res_struct = Custom.resolve_resource(resource)

    Enum.into(value, %{}, fn {key, field_value} ->
      internal_key = convert_resource_key(key, res_struct, formatter, direction)

      # Look up field or relationship from the spec directly
      field_or_rel =
        if is_map(resource_lookups) do
          Ash.Info.Manifest.get_field_or_relationship(resource_lookups, resource, internal_key)
        end

      formatted_value =
        if is_nil(field_or_rel) and direction == :output and
             unlisted_resource?(resource, resource_lookups) do
          format_unlisted_field(field_value, resource, internal_key, formatter, resource_lookups)
        else
          format(field_value, field_or_rel, [], formatter, direction, resource_lookups)
        end

      output_key =
        case direction do
          :input -> internal_key
          :output -> FieldFormatter.format_field_for_client(internal_key, res_struct, formatter)
        end

      {output_key, formatted_value}
    end)
  end

  # Resource structs only reach the formatter on output paths that skip the RPC
  # result processor — typed channel payloads carry the publication's
  # `transform` result verbatim. Reduce them to their public fields the way
  # `ResultProcessor` does (unloaded and forbidden values become `nil`) and
  # format the resulting map, so nothing private reaches the serializer.
  defp format_resource(%module{} = value, _resource, formatter, :output, resource_lookups) do
    if Helpers.ash_resource?(module) do
      value
      |> public_resource_map(module, resource_lookups)
      |> format_resource(module, formatter, :output, resource_lookups)
    else
      value
    end
  end

  defp format_resource(value, _resource, _formatter, _direction, _resource_lookups), do: value

  defp public_resource_map(struct, module, resource_lookups) do
    public? = public_field_predicate(module, resource_lookups)

    struct
    |> Map.from_struct()
    |> Enum.reduce(%{}, fn {key, field_value}, acc ->
      if public?.(key), do: Map.put(acc, key, drop_unavailable(field_value)), else: acc
    end)
  end

  # The manifest lists only public fields and relationships. A resource missing
  # from it (e.g. an embedded resource that no RPC resource references) falls
  # back to Ash's own public field list rather than exposing every struct key.
  defp public_field_predicate(module, resource_lookups) do
    case is_map(resource_lookups) && Map.get(resource_lookups, module) do
      %Ash.Info.Manifest.Resource{} = res ->
        &Ash.Info.Manifest.Resource.has_field?(res, &1)

      _ ->
        names = module |> Ash.Resource.Info.public_fields() |> MapSet.new(& &1.name)
        &MapSet.member?(names, &1)
    end
  end

  # A resource the manifest doesn't list (an embedded resource reachable only
  # from a typed channel payload, say) has no manifest field types, so its
  # fields are formatted from Ash's own field definitions instead.
  defp unlisted_resource?(resource, resource_lookups) do
    is_atom(resource) and not is_nil(resource) and Helpers.ash_resource?(resource) and
      not (is_map(resource_lookups) and Map.has_key?(resource_lookups, resource))
  end

  defp format_unlisted_field(value, resource, key, formatter, resource_lookups) do
    case Ash.Resource.Info.field(resource, key) do
      %{destination: dest, cardinality: :many} when is_list(value) ->
        Enum.map(value, &format_resource(&1, dest, formatter, :output, resource_lookups))

      %{destination: dest} ->
        format_resource(value, dest, formatter, :output, resource_lookups)

      %{type: type} = field when not is_nil(type) ->
        constraints = Map.get(field, :constraints) || []
        format(value, type, constraints, formatter, :output, resource_lookups)

      _ ->
        value
    end
  end

  defp drop_unavailable(%Ash.NotLoaded{}), do: nil
  defp drop_unavailable(%Ash.ForbiddenField{}), do: nil
  defp drop_unavailable(value), do: value

  defp convert_resource_key(key, res_struct, formatter, :input) when is_binary(key) do
    case Custom.original_field_name(res_struct, key) do
      original when is_atom(original) and not is_nil(original) -> original
      _ -> FieldFormatter.parse_input_field(key, formatter)
    end
  end

  defp convert_resource_key(key, _res_struct, _formatter, :input), do: key
  defp convert_resource_key(key, _res_struct, _formatter, :output), do: key

  # ---------------------------------------------------------------------------
  # TypedStruct Handler — types with typescript_field_names callback
  # ---------------------------------------------------------------------------

  defp format_typed_struct(value, type_info, formatter, direction, resource_lookups)
       when is_map(value) do
    {ts_field_names, reverse_map} = typed_struct_field_maps(type_info)

    Enum.into(value, %{}, fn {key, field_value} ->
      internal_key = convert_typed_struct_key(key, reverse_map, formatter, direction)

      sub_type = Type.find_field_type(type_info, internal_key)

      formatted_value =
        format(field_value, sub_type, [], formatter, direction, resource_lookups)

      output_key =
        case direction do
          :input -> internal_key
          :output -> get_typed_struct_output_key(internal_key, ts_field_names, formatter)
        end

      {output_key, formatted_value}
    end)
  end

  defp format_typed_struct(value, _type_info, _formatter, _direction, _resource_lookups),
    do: value

  defp convert_typed_struct_key(key, reverse_map, formatter, :input) when is_binary(key) do
    case Map.get(reverse_map, key) do
      nil -> FieldFormatter.parse_input_field(key, formatter)
      internal -> internal
    end
  end

  defp convert_typed_struct_key(key, _reverse_map, _formatter, _direction), do: key

  defp get_typed_struct_output_key(internal_key, ts_field_names, formatter) do
    case Map.get(ts_field_names, internal_key) do
      nil -> FieldFormatter.format_field_name(internal_key, formatter)
      client_name -> client_name
    end
  end

  # Returns `{forward, reverse}` typescript field-name maps for a typed struct,
  # preferring the precomputed decoration. Field/relationship types reach this
  # already resolved to their decorated `%Type{}` (via the `:type_ref` dispatch),
  # so the fast path hits without a lookup. Undecorated types (e.g. some
  # `action.returns` structs) resolve the decorated type from the type lookup by
  # module, and fall back to live reflection only when the module isn't a named
  # type in the manifest.
  defp typed_struct_field_maps(type_info) do
    with nil <- Custom.type_field_name_mappings_pair(type_info),
         module = Type.effective_module(type_info),
         nil <-
           Custom.type_field_name_mappings_pair(
             Ash.Info.Manifest.get_type(AshTypescript.type_lookup(), module)
           ) do
      {Helpers.typescript_field_names(module), Helpers.typescript_field_names_reverse(module)}
    end
  end

  # ---------------------------------------------------------------------------
  # Typed Map Handler — types with field constraints but no field name mapping
  # ---------------------------------------------------------------------------

  defp format_typed_map(value, type_info, formatter, direction, resource_lookups)
       when is_map(value) do
    fields = Type.get_fields(type_info)

    if fields == [] do
      value
    else
      Enum.into(value, %{}, fn {key, field_value} ->
        internal_key =
          case direction do
            :input -> FieldFormatter.parse_input_field(key, formatter)
            :output -> key
          end

        sub_type = Type.find_field_type(type_info, internal_key)

        formatted_value =
          format(field_value, sub_type, [], formatter, direction, resource_lookups)

        output_key =
          case direction do
            :input -> internal_key
            :output -> FieldFormatter.format_field_name(internal_key, formatter)
          end

        {output_key, formatted_value}
      end)
    end
  end

  defp format_typed_map(value, _type_info, _formatter, _direction, _resource_lookups), do: value

  # ---------------------------------------------------------------------------
  # Tuple Handler
  # ---------------------------------------------------------------------------

  defp format_tuple(value, type_info, formatter, direction, resource_lookups)
       when is_tuple(value) do
    fields = Type.get_fields(type_info)

    # Convert tuple to map using field names as keys
    map_value =
      case fields do
        [%{name: _} | _] ->
          fields
          |> Enum.with_index()
          |> Enum.into(%{}, fn {field, index} ->
            {field.name, elem(value, index)}
          end)

        _ ->
          %{}
      end

    dispatch_struct_or_map(map_value, type_info, formatter, direction, resource_lookups)
  end

  defp format_tuple(value, type_info, formatter, direction, resource_lookups)
       when is_map(value) do
    dispatch_struct_or_map(value, type_info, formatter, direction, resource_lookups)
  end

  defp format_tuple(value, _type_info, _formatter, _direction, _resource_lookups), do: value

  # ---------------------------------------------------------------------------
  # Keyword Handler
  # ---------------------------------------------------------------------------

  defp format_keyword(value, type_info, formatter, direction, resource_lookups)
       when is_list(value) do
    map_value = Enum.into(value, %{})
    dispatch_struct_or_map(map_value, type_info, formatter, direction, resource_lookups)
  end

  defp format_keyword(value, type_info, formatter, direction, resource_lookups)
       when is_map(value) do
    dispatch_struct_or_map(value, type_info, formatter, direction, resource_lookups)
  end

  defp format_keyword(value, _type_info, _formatter, _direction, _resource_lookups), do: value

  # Shared: dispatch to typed_struct (if has field name mapping) or typed_map
  defp dispatch_struct_or_map(map_value, type_info, formatter, direction, resource_lookups) do
    inst = Type.effective_module(type_info)

    if Helpers.has_typescript_field_names?(inst) do
      format_typed_struct(map_value, type_info, formatter, direction, resource_lookups)
    else
      format_typed_map(map_value, type_info, formatter, direction, resource_lookups)
    end
  end

  # ---------------------------------------------------------------------------
  # Union Handler
  # ---------------------------------------------------------------------------

  defp format_union(value, type_info, formatter, direction, resource_lookups) do
    members = type_info.members || []
    storage_type = Keyword.get(type_info.constraints || [], :storage)

    case direction do
      :input ->
        format_union_input(value, members, formatter, resource_lookups)

      :output ->
        format_union_output(value, members, storage_type, formatter, resource_lookups)
    end
  end

  defp format_union_input(value, members, formatter, resource_lookups) do
    case identify_union_member_spec(value, members, formatter) do
      {:ok, member} ->
        client_key = find_client_key_for_member(value, member.name, formatter)
        member_value = Map.get(value, client_key)

        formatted_value =
          format(member_value, member.type, [], formatter, :input, resource_lookups)

        maybe_inject_tag(formatted_value, member)

      {:error, error} ->
        throw(error)
    end
  end

  # Raw union values only appear on output paths that skip the RPC result
  # processor (typed channel payloads); give them the `%{member => value}` shape
  # `ResultProcessor` produces.
  defp format_union_output(
         %Ash.Union{type: type, value: value},
         members,
         storage_type,
         formatter,
         resource_lookups
       ) do
    format_union_output(%{type => value}, members, storage_type, formatter, resource_lookups)
  end

  defp format_union_output(value, members, storage_type, formatter, resource_lookups) do
    case find_union_member_spec(value, members) do
      %{} = member ->
        member_data =
          extract_union_member_data_spec(value, member, storage_type, formatter)

        formatted_member_value =
          format(member_data, member.type, [], formatter, :output, resource_lookups)

        formatted_member_name = FieldFormatter.format_field_name(member.name, formatter)
        %{formatted_member_name => formatted_member_value}

      nil ->
        %{}
    end
  end

  # ---------------------------------------------------------------------------
  # Union Helper Functions
  # ---------------------------------------------------------------------------

  # Identify which union member matches the input (spec members version)
  defp identify_union_member_spec(%{} = map, members, formatter) do
    case identify_tagged_union_member_spec(map, members, formatter) do
      {:ok, member} -> {:ok, member}
      :not_found -> identify_key_based_union_member_spec(map, members, formatter)
    end
  end

  defp identify_union_member_spec(_value, _members, _formatter) do
    {:error, {:invalid_union_input, :not_a_map}}
  end

  defp identify_tagged_union_member_spec(map, members, formatter) do
    case Enum.find(members, fn member ->
           tag_field = Map.get(member, :tag)
           tag_value = Map.get(member, :tag_value)

           tag_field != nil and
             has_matching_tag?(map, tag_field, tag_value, formatter)
         end) do
      nil -> :not_found
      member -> {:ok, member}
    end
  end

  defp identify_key_based_union_member_spec(map, members, formatter) do
    output_formatter = AshTypescript.Rpc.output_field_formatter()

    member_names =
      Enum.map(members, fn m ->
        FieldFormatter.format_field_name(to_string(m.name), output_formatter)
      end)

    matching_members =
      Enum.filter(members, fn member ->
        Enum.any?(Map.keys(map), fn client_key ->
          internal_key = FieldFormatter.parse_input_field(client_key, formatter)
          to_string(internal_key) == to_string(member.name)
        end)
      end)

    case matching_members do
      [] ->
        {:error, {:invalid_union_input, :no_member_key, member_names}}

      [single_member] ->
        {:ok, single_member}

      multiple_members ->
        found_keys =
          Enum.map(multiple_members, fn m ->
            FieldFormatter.format_field_name(to_string(m.name), output_formatter)
          end)

        {:error, {:invalid_union_input, :multiple_member_keys, found_keys, member_names}}
    end
  end

  defp has_matching_tag?(map, tag_field, tag_value, formatter) do
    Enum.any?(map, fn {key, value} ->
      internal_key = FieldFormatter.parse_input_field(key, formatter)
      internal_key == tag_field && value == tag_value
    end)
  end

  defp find_client_key_for_member(map, member_name, formatter) do
    Enum.find(Map.keys(map), fn key ->
      internal_key = FieldFormatter.parse_input_field(key, formatter)
      internal_key == member_name or to_string(internal_key) == to_string(member_name)
    end)
  end

  # Find union member for output (matches on map keys by member name)
  defp find_union_member_spec(data, members) do
    map_keys = MapSet.new(Map.keys(data))
    Enum.find(members, fn member -> MapSet.member?(map_keys, member.name) end)
  end

  defp extract_union_member_data_spec(data, member, storage_type, formatter) do
    case storage_type do
      :type_and_value ->
        data[member.name]

      :map_with_tag ->
        tag_field = Map.get(member, :tag)
        member_data = data[member.name]

        if tag_field && is_map(member_data) && Map.has_key?(member_data, tag_field) do
          tag_value = Map.get(member_data, tag_field)
          formatted_tag_field = FieldFormatter.format_field_name(tag_field, formatter)

          member_data
          |> Map.delete(tag_field)
          |> Map.put(formatted_tag_field, tag_value)
        else
          member_data
        end

      _ ->
        data[member.name]
    end
  end

  defp maybe_inject_tag(formatted_value, member) when is_map(formatted_value) do
    tag_field = Map.get(member, :tag)
    tag_value = Map.get(member, :tag_value)

    if tag_field && tag_value do
      Map.put(formatted_value, tag_field, tag_value)
    else
      formatted_value
    end
  end

  defp maybe_inject_tag(value, _member), do: value
end
