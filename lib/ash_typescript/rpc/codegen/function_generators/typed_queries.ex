# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.Codegen.FunctionGenerators.TypedQueries do
  @moduledoc """
  Generates TypeScript typed query types and field constants.

  Typed queries provide compile-time type safety for server-side rendered data
  and allow the same field selections to be used for client-side refetching.
  """

  import AshTypescript.Codegen
  import AshTypescript.Helpers

  alias Ash.Info.Manifest.Type
  alias AshTypescript.Rpc.Codegen.FunctionGenerators.JsdocGenerator
  alias AshTypescript.Rpc.RequestedFieldsProcessor
  alias AshTypescript.TypeSystem.CustomTypeFields
  alias AshTypescript.TypeSystem.Introspection

  @doc """
  Generates the typed queries section for TypeScript output.

  Returns an empty string if no typed queries are defined.
  """
  def generate_typed_queries_section(
        [],
        _rpc_resources_and_actions,
        _all_resources
      ),
      do: ""

  def generate_typed_queries_section(
        typed_queries,
        rpc_resources_and_actions,
        all_resources
      ) do
    queries_by_resource =
      Enum.group_by(typed_queries, fn {resource, _action, _query} -> resource end)

    sections =
      queries_by_resource
      |> Enum.sort_by(fn {resource, _queries} -> inspect(resource) end)
      |> Enum.map(fn {resource, queries} ->
        resource_name = build_resource_type_name(resource)

        query_types_and_consts =
          Enum.map(queries, fn {resource, action, typed_query} ->
            generate_typed_query_type_and_const(
              resource,
              action,
              typed_query,
              rpc_resources_and_actions,
              all_resources
            )
          end)

        """
        // #{resource_name} Typed Queries
        #{Enum.join(query_types_and_consts, "\n\n")}
        """
      end)

    """
    // ============================
    // Typed Queries
    // ============================
    // Use these types and field constants for server-side rendering and data fetching.
    // The field constants can be used with the corresponding RPC actions for client-side refetching.

    #{Enum.join(sections, "\n\n")}
    """
  end

  @doc """
  Generates a single typed query type and const declaration.
  """
  def generate_typed_query_type_and_const(
        resource,
        action,
        typed_query,
        rpc_resources_and_actions,
        _all_resources
      ) do
    resource_name = build_resource_type_name(resource)

    atomized_fields =
      RequestedFieldsProcessor.atomize_requested_fields(typed_query.fields, resource)

    case RequestedFieldsProcessor.process(resource, action.name, atomized_fields) do
      {:ok, {_select, _load, _template}} ->
        # Both type and const need to use mapped field names since UserResourceSchema has mapped names
        type_fields = format_typed_query_fields_type_for_typescript(atomized_fields, resource)

        # Type names are always PascalCase in TypeScript
        type_name =
          typed_query.ts_result_type_name ||
            "#{snake_to_pascal_case(typed_query.name)}Result"

        # Const names use the configured field formatter
        const_name =
          typed_query.ts_fields_const_name || format_output_field(typed_query.name)

        is_array = action.type == :read && !action.get?

        result_type =
          if is_array do
            "Array<InferResult<#{resource_name}ResourceSchema, #{type_fields}>>"
          else
            "InferResult<#{resource_name}ResourceSchema, #{type_fields}>"
          end

        const_fields = format_typed_query_fields_const_for_typescript(atomized_fields, resource)

        fields_type = find_matching_rpc_fields_type(resource, action, rpc_resources_and_actions)
        jsdoc = JsdocGenerator.generate_typed_query_jsdoc(typed_query, resource)

        """
        #{jsdoc}
        export type #{type_name} = #{result_type};

        #{jsdoc}
        export const #{const_name} = #{const_fields}#{satisfies_clause(fields_type)};
        """

      {:error, error} ->
        raise "Error processing typed query #{typed_query.name}: #{inspect(error)}"
    end
  end

  defp satisfies_clause(nil), do: ""
  defp satisfies_clause(fields_type), do: " satisfies #{fields_type}"

  defp find_matching_rpc_fields_type(resource, action, rpc_resources_and_actions) do
    matches =
      rpc_resources_and_actions
      |> Enum.filter(fn {rpc_resource, rpc_action, _rpc_action_config} ->
        rpc_resource == resource && rpc_action.name == action.name
      end)
      |> Enum.sort_by(fn {_resource, _action, rpc_action_config} ->
        is_get =
          Map.get(rpc_action_config, :get?, false) or
            (Map.get(rpc_action_config, :get_by) || []) != []

        # Prefer non-get actions (list-style) for typed queries, then sort alphabetically
        {is_get, to_string(rpc_action_config.name)}
      end)

    case List.first(matches) do
      {_resource, _action, rpc_action_config} ->
        rpc_action_name = to_string(rpc_action_config.name)
        "#{snake_to_pascal_case(rpc_action_name)}Fields"

      nil ->
        nil
    end
  end

  defp format_typed_query_fields_const_for_typescript(fields, resource) do
    "[" <> format_fields_array(fields, resource, {:resource, resource}) <> "]"
  end

  defp format_typed_query_fields_type_for_typescript(fields, resource) do
    "[" <> format_fields_array(fields, resource, {:resource, resource}) <> "]"
  end

  # Field names are formatted for `resource` at every level, except the
  # sub-fields of a custom type with declared fields, which take their client
  # names (`AshTypescript.TypeSystem.CustomTypeFields.client_name/2`). `scope`
  # is what the fields at this level belong to, to find such a type: see
  # `child_scope/2`.
  defp format_fields_array(fields, resource, scope) do
    Enum.map_join(fields, ", ", &format_field_item(&1, resource, scope))
  end

  defp format_field_item(field, resource, scope) when is_atom(field) do
    ~s["#{format_field_name(field, resource, scope)}"]
  end

  defp format_field_item({field, nested_fields}, resource, scope)
       when is_atom(field) and is_list(nested_fields) do
    "{ #{format_field_name(field, resource, scope)}: [#{format_fields_array(nested_fields, resource, child_scope(scope, field))}] }"
  end

  defp format_field_item({field, {args, nested_fields}}, resource, scope)
       when is_atom(field) and is_map(args) and is_list(nested_fields) do
    args_json = format_args_map(args, resource)

    "{ #{format_field_name(field, resource, scope)}: { #{formatted_args_field()}: #{args_json}, #{formatted_fields_field()}: [#{format_fields_array(nested_fields, resource, child_scope(scope, field))}] } }"
  end

  defp format_field_item({field, nested_fields}, resource, scope)
       when is_atom(field) and is_map(nested_fields) do
    case nested_fields do
      %{args: args, fields: fields} ->
        args_json = format_args_map(args, resource)

        "{ #{format_field_name(field, resource, scope)}: { #{formatted_args_field()}: #{args_json}, #{formatted_fields_field()}: [#{format_fields_array(fields, resource, child_scope(scope, field))}] } }"

      _ ->
        inspect(nested_fields)
    end
  end

  defp format_field_item(%{} = field_map, resource, scope) do
    formatted_pairs =
      field_map
      |> Enum.sort_by(fn {k, _v} -> to_string(k) end)
      |> Enum.map_join(", ", fn {k, v} ->
        key = format_field_name(k, resource, scope)
        value = format_field_item(v, resource, child_scope(scope, k))
        "#{key}: #{value}"
      end)

    "{ #{formatted_pairs} }"
  end

  defp format_field_item(list, resource, scope) when is_list(list) do
    "[#{format_fields_array(list, resource, scope)}]"
  end

  defp format_field_item(field, _resource, _scope), do: inspect(field)

  defp format_field_name(name, resource, {:custom_type, fields}) do
    case Enum.find(fields, &(&1.name == name)) do
      nil -> format_field_name(name, resource)
      field -> CustomTypeFields.client_name(field, AshTypescript.Rpc.output_field_formatter())
    end
  end

  defp format_field_name(name, resource, _scope), do: format_field_name(name, resource)

  defp format_field_name(atom, resource) do
    formatter = AshTypescript.Rpc.output_field_formatter()
    AshTypescript.FieldFormatter.format_field_for_client(atom, resource, formatter)
  end

  # What the fields selected under `field` belong to: a resource (through a
  # relationship or an embedded resource), a typed container's fields, a
  # union's members, or a custom type's declared fields; `:none` otherwise.
  defp child_scope({:resource, resource}, field) do
    case Map.get(AshTypescript.resource_lookup(), resource) do
      %Ash.Info.Manifest.Resource{} = api_resource ->
        relationship =
          api_resource
          |> Ash.Info.Manifest.Resource.all_relationships()
          |> Enum.find(&(&1.name == field))

        if relationship do
          {:resource, relationship.destination}
        else
          api_resource
          |> Ash.Info.Manifest.Resource.all_fields()
          |> Enum.find(&(&1.name == field))
          |> case do
            nil -> :none
            %{type: type} -> type_scope(type)
          end
        end

      nil ->
        :none
    end
  end

  defp child_scope({:fields, type}, field), do: type_scope(Type.find_field_type(type, field))

  defp child_scope({:members, members}, member) do
    case Enum.find(members, &(&1.name == member)) do
      %{type: type} -> type_scope(type)
      nil -> :none
    end
  end

  # The `fields` of a calculation with arguments returning a custom type with
  # declared fields (`%{args: …, fields: […]}`) are that type's sub-fields.
  defp child_scope({:custom_type, _fields} = scope, :fields), do: scope

  defp child_scope(_scope, _field), do: :none

  defp type_scope(%Type{kind: :type_ref, module: module}),
    do: type_scope(Introspection.named_type_definition(module))

  defp type_scope(%Type{kind: :array, item_type: item_type}), do: type_scope(item_type)

  defp type_scope(%Type{kind: kind} = type) when kind in [:resource, :embedded_resource],
    do: {:resource, type.resource_module || type.module}

  defp type_scope(%Type{kind: :union, members: members}), do: {:members, members || []}

  defp type_scope(%Type{kind: kind} = type) when kind in [:map, :keyword, :struct, :tuple],
    do: {:fields, type}

  defp type_scope(%Type{} = type) do
    case CustomTypeFields.fields_of(type) do
      nil -> :none
      fields -> {:custom_type, fields}
    end
  end

  defp type_scope(_type), do: :none

  defp format_args_map(args, resource) do
    formatted_args =
      args
      |> Enum.sort_by(fn {k, _v} -> to_string(k) end)
      |> Enum.map_join(", ", fn {k, v} ->
        "\"#{format_field_name(k, resource)}\": #{Jason.encode!(v)}"
      end)

    "{ #{formatted_args} }"
  end
end
