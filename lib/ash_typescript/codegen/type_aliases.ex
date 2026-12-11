# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Codegen.TypeAliases do
  @moduledoc """
  Generates TypeScript type aliases for Ash types (e.g., UUID, Decimal, DateTime, etc.).
  """

  alias Ash.Info.Manifest.Type
  alias AshTypescript.Codegen.TypeMapper
  alias AshTypescript.TypeSystem.CustomTypeFields
  alias AshTypescript.TypeSystem.Introspection

  # Primitive kinds whose TypeScript rendering is a declared alias, mapped to
  # the type module that declares it (mirrors `TypeMapper`'s kind fallback).
  @kind_alias_modules %{
    decimal: Ash.Type.Decimal,
    uuid: Ash.Type.UUID,
    date: Ash.Type.Date,
    time: Ash.Type.Time,
    time_usec: Ash.Type.TimeUsec,
    datetime: Ash.Type.DateTime,
    utc_datetime: Ash.Type.UtcDatetime,
    utc_datetime_usec: Ash.Type.UtcDatetimeUsec,
    naive_datetime: Ash.Type.NaiveDatetime,
    duration: Ash.Type.Duration,
    binary: Ash.Type.Binary
  }

  @doc """
  Generates TypeScript type aliases for all Ash types used in resources, actions, and calculations.

  `extra_types` are additional `%Ash.Info.Manifest.Type{}` roots rendered into
  the same file outside any resource (e.g. typed channel payload types).
  """
  def generate_ash_type_aliases(resources, resource_lookup \\ nil, extra_types \\ [])

  def generate_ash_type_aliases(resources, nil, extra_types) do
    generate_ash_type_aliases(resources, AshTypescript.resource_lookup(), extra_types)
  end

  def generate_ash_type_aliases(resources, resource_lookup, extra_types)
      when is_map(resource_lookup) do
    # Derive embedded resources from resource_lookup instead of re-scanning
    embedded_resources =
      resource_lookup
      |> Map.values()
      |> Enum.filter(& &1.embedded?)
      |> Enum.map(& &1.module)

    all_resources = Enum.uniq(resources ++ embedded_resources)
    action_lookup = AshTypescript.action_lookup()

    # Collect all types from spec resources (fields + action arguments + returns)
    types =
      Enum.reduce(all_resources, MapSet.new(), fn resource, types ->
        case Map.get(resource_lookup, resource) do
          %Ash.Info.Manifest.Resource{} = api_resource ->
            types = collect_types_from_api_resource(api_resource, types)
            collect_types_from_action_lookup(resource, action_lookup, types)

          nil ->
            raise "TypeAliases: resource #{inspect(resource)} not found in resource_lookup"
        end
      end)

    extra_types
    |> Enum.reduce(types, &collect_type_module/2)
    |> generate_aliases()
  end

  defp collect_types_from_api_resource(api_resource, types) do
    api_resource.fields
    |> Map.values()
    |> Enum.reduce(types, fn field, types ->
      # Collect the field's type module
      types = collect_type_module(field.type, types)

      # For calculations with arguments, collect argument types
      if field.kind == :calculation && is_list(field.arguments) do
        Enum.reduce(field.arguments, types, fn arg, types ->
          collect_type_module(arg.type, types)
        end)
      else
        types
      end
    end)
  end

  # Collects every type module whose alias the type mapper may reference when
  # rendering `type`, walking nested positions the mapper also renders inline:
  # array items, union members, typed map/keyword/struct fields, tuple
  # elements, the definitions of named types (NewTypes) and the declared
  # fields of custom types (`CustomTypeFields`). Resources and
  # embedded resources are leaves — their fields are collected per resource.
  defp collect_type_module(%Type{kind: :array, item_type: item_type}, types) do
    collect_type_module(item_type, types)
  end

  defp collect_type_module(%Type{kind: :union, members: members} = type, types) do
    Enum.reduce(members || [], put_type_module(type, types), fn member, types ->
      collect_type_module(member.type, types)
    end)
  end

  defp collect_type_module(%Type{kind: kind} = type, types)
       when kind in [:map, :keyword, :struct, :tuple] do
    type
    |> Type.get_fields()
    |> Enum.reduce(put_type_module(type, types), fn field, types ->
      collect_type_module(field.type, types)
    end)
  end

  # Named types render as their full definition, so walk it once. The module
  # is recorded before recursing, which also stops self-referential types.
  defp collect_type_module(%Type{kind: :type_ref, module: module} = type, types)
       when is_atom(module) and not is_nil(module) do
    if MapSet.member?(types, module) do
      types
    else
      types = put_type_module(type, types)

      module
      |> Introspection.named_type_definition()
      |> collect_type_module(types)
    end
  end

  # A custom type with declared fields renders them in the
  # `__customTypeFields` marker, so their types are walked too.
  defp collect_type_module(%Type{} = type, types) do
    types =
      type
      |> put_type_module(types)
      |> put_kind_alias_module(type)

    Enum.reduce(CustomTypeFields.fields_of(type) || [], types, fn field, types ->
      collect_type_module(field.type, types)
    end)
  end

  defp collect_type_module(_, types), do: types

  defp put_type_module(%Type{module: module}, types)
       when is_atom(module) and not is_nil(module) do
    if Ash.Type.ash_type?(module), do: MapSet.put(types, module), else: types
  end

  defp put_type_module(_type, types), do: types

  # A NewType wrapping a primitive is rendered from its kind (e.g. a NewType
  # over `:utc_datetime` renders as `UtcDateTime`) unless it has its own
  # mapping, so the kind's alias has to be declared too.
  defp put_kind_alias_module(types, %Type{kind: kind, module: module} = type)
       when is_map_key(@kind_alias_modules, kind) and is_atom(module) and not is_nil(module) do
    if Ash.Type.NewType.new_type?(module) and
         TypeMapper.unknown_module_mapping(type) == :unsupported do
      MapSet.put(types, Map.fetch!(@kind_alias_modules, kind))
    else
      types
    end
  end

  defp put_kind_alias_module(types, _type), do: types

  # Collects type modules from action_lookup entries for a given resource
  defp collect_types_from_action_lookup(resource_module, action_lookup, types) do
    action_lookup
    |> Enum.filter(fn {{res, _action_name}, _action} -> res == resource_module end)
    |> Enum.reduce(types, fn {_key, action}, types ->
      # Collect from action inputs (unified arguments + accepted attributes)
      types =
        Enum.reduce(action.inputs, types, fn input, types ->
          collect_type_module(input.type, types)
        end)

      # Collect from action metadata (rendered in the action's metadata type)
      types =
        Enum.reduce(action.metadata || [], types, fn metadata, types ->
          collect_type_module(metadata.type, types)
        end)

      # Collect from action returns (for generic actions)
      case action.returns do
        %Type{} = return_type -> collect_type_module(return_type, types)
        _ -> types
      end
    end)
  end

  defp generate_aliases(types) do
    types
    |> Enum.map(fn type ->
      case type do
        {:array, type} -> type
        type -> type
      end
    end)
    |> Enum.uniq()
    |> Enum.map(&generate_ash_type_alias/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.sort()
    |> Enum.join("\n")
  end

  # Primitive types that don't need aliases
  defp generate_ash_type_alias(Ash.Type.Struct), do: ""
  defp generate_ash_type_alias(Ash.Type.Union), do: ""
  defp generate_ash_type_alias(Ash.Type.Atom), do: ""
  defp generate_ash_type_alias(Ash.Type.Boolean), do: ""
  defp generate_ash_type_alias(Ash.Type.Integer), do: ""
  defp generate_ash_type_alias(Ash.Type.Float), do: ""
  defp generate_ash_type_alias(Ash.Type.Map), do: ""
  defp generate_ash_type_alias(Ash.Type.Keyword), do: ""
  defp generate_ash_type_alias(Ash.Type.Tuple), do: ""
  defp generate_ash_type_alias(Ash.Type.String), do: ""
  defp generate_ash_type_alias(Ash.Type.CiString), do: ""
  defp generate_ash_type_alias(Ash.Type.Term), do: ""

  # Types that need TypeScript aliases
  defp generate_ash_type_alias(Ash.Type.UUID), do: "export type UUID = string;"
  defp generate_ash_type_alias(Ash.Type.UUIDv7), do: "export type UUIDv7 = string;"
  defp generate_ash_type_alias(Ash.Type.Decimal), do: "export type Decimal = string;"
  defp generate_ash_type_alias(Ash.Type.Date), do: "export type AshDate = string;"
  defp generate_ash_type_alias(Ash.Type.Time), do: "export type Time = string;"
  defp generate_ash_type_alias(Ash.Type.TimeUsec), do: "export type TimeUsec = string;"
  defp generate_ash_type_alias(Ash.Type.UtcDatetime), do: "export type UtcDateTime = string;"

  defp generate_ash_type_alias(Ash.Type.UtcDatetimeUsec),
    do: "export type UtcDateTimeUsec = string;"

  defp generate_ash_type_alias(Ash.Type.DateTime), do: "export type DateTime = string;"
  defp generate_ash_type_alias(Ash.Type.NaiveDatetime), do: "export type NaiveDateTime = string;"
  defp generate_ash_type_alias(Ash.Type.Duration), do: "export type Duration = string;"
  defp generate_ash_type_alias(Ash.Type.DurationName), do: "export type DurationName = string;"
  defp generate_ash_type_alias(Ash.Type.Binary), do: "export type Binary = string;"
  defp generate_ash_type_alias(Ash.Type.Vector), do: "export type AshVector = number[];"

  defp generate_ash_type_alias(Ash.Type.UrlEncodedBinary),
    do: "export type UrlEncodedBinary = string;"

  defp generate_ash_type_alias(Ash.Type.File), do: "export type File = any;"
  defp generate_ash_type_alias(Ash.Type.Function), do: "export type Function = any;"
  defp generate_ash_type_alias(Ash.Type.Module), do: "export type ModuleName = string;"
  defp generate_ash_type_alias(AshDoubleEntry.ULID), do: "export type ULID = string;"

  defp generate_ash_type_alias(AshPostgres.Ltree),
    do:
      "export type AshPostgresLtreeFlexible = string | string[];\nexport type AshPostgresLtreeArray = string[];"

  defp generate_ash_type_alias(AshMoney.Types.Money),
    do: "export type Money = { amount: string; currency: string };"

  defp generate_ash_type_alias(type) do
    cond do
      get_type_mapping_override(type) != nil ->
        ""

      Introspection.is_custom_type?(type) ->
        ""

      Ash.Type.NewType.new_type?(type) or Spark.implements_behaviour?(type, Ash.Type.Enum) ->
        ""

      is_atom(type) and not is_nil(type) and Ash.Resource.Info.resource?(type) and
          Ash.Resource.Info.embedded?(type) ->
        ""

      true ->
        TypeMapper.raise_unsupported_type!(type)
    end
  end

  defp get_type_mapping_override(type) when is_atom(type) do
    type_mapping_overrides = AshTypescript.type_mapping_overrides()

    case List.keyfind(type_mapping_overrides, type, 0) do
      {^type, ts_type} -> ts_type
      nil -> nil
    end
  end

  defp get_type_mapping_override(_type), do: nil
end
