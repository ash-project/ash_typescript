# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.Codegen.TypeGenerators.ResultTypes do
  @moduledoc """
  Generates TypeScript result types for RPC actions.

  Result types define the shape of data returned from RPC actions, including:
  - Field selection types (which fields can be selected)
  - Inferred result types (what the result looks like given a field selection)
  - Pagination wrapper types (for paginated results)
  - Metadata integration (for actions that return metadata)
  """

  import AshTypescript.Codegen
  import AshTypescript.Helpers

  alias AshTypescript.Codegen.TypeMapper
  alias AshTypescript.Rpc.Codegen.Helpers.ActionIntrospection
  alias AshTypescript.Rpc.Codegen.TypeGenerators.MetadataTypes
  alias AshTypescript.Rpc.Codegen.TypeGenerators.PaginationTypes
  alias AshTypescript.Rpc.Codegen.TypeGenerators.RestrictedSchema
  alias AshTypescript.TypeSystem.CustomTypeFields

  @doc """
  Generates the TypeScript result type for an RPC action.

  The generated type includes:
  - A Fields type (what fields can be selected)
  - An InferResult type (what the result will be given a field selection)
  - Optional metadata types (if metadata is enabled)
  - Optional pagination types (if the action supports pagination)

  ## Parameters

    * `resource` - The Ash resource
    * `action` - The Ash action
    * `rpc_action` - The RPC action configuration
    * `rpc_action_name` - The snake_case name of the RPC action

  ## Returns

  A string containing the TypeScript type definitions for this action's result.
  """
  def generate_result_type(resource, action, rpc_action, rpc_action_name, resource_lookup) do
    rpc_action_name_pascal = snake_to_pascal_case(rpc_action_name)

    # Get restricted schema if load restrictions are configured
    {schema_def, schema_ref} =
      RestrictedSchema.get_schema_and_reference(
        resource,
        rpc_action,
        rpc_action_name_pascal,
        resource_lookup
      )

    # Check both Ash's native get? and RPC's get?/get_by options
    ash_get? = action.type == :read and Map.get(action, :get?, false)
    rpc_get? = Map.get(rpc_action, :get?, false)
    rpc_get_by = (Map.get(rpc_action, :get_by) || []) != []

    is_get_action = ash_get? or rpc_get? or rpc_get_by

    # When not_found_error? is true (default), don't add | null (errors are returned instead)
    # If not explicitly set (nil), use the global config default
    not_found_error? =
      case Map.get(rpc_action, :not_found_error?) do
        nil -> AshTypescript.Rpc.not_found_error?()
        value -> value
      end

    null_suffix = if not_found_error?, do: "", else: " | null"

    # Helper to prepend schema definition if it exists
    prepend_schema_def = fn result ->
      if schema_def do
        schema_def <> "\n" <> result
      else
        result
      end
    end

    case {action.type, is_get_action} do
      {:read, true} ->
        metadata_type =
          MetadataTypes.generate_action_metadata_type(
            resource,
            action,
            rpc_action,
            rpc_action_name_pascal
          )

        has_metadata =
          MetadataTypes.metadata_enabled?(
            MetadataTypes.exposed_metadata_fields(resource, rpc_action)
          )

        result =
          if has_metadata do
            """
            export type #{rpc_action_name_pascal}Fields = #{unified_field_selection_ref(schema_ref, rpc_action)}[];
            #{metadata_type}
            export type Infer#{rpc_action_name_pascal}Result<
              Fields extends Readonly<#{rpc_action_name_pascal}Fields>,
              MetadataFields extends ReadonlyArray<keyof #{rpc_action_name_pascal}Metadata> = []
            > = (InferResult<#{schema_ref}, Fields> & Pick<#{rpc_action_name_pascal}Metadata, MetadataFields[number]>)#{null_suffix};
            """
          else
            """
            export type #{rpc_action_name_pascal}Fields = #{unified_field_selection_ref(schema_ref, rpc_action)}[];
            export type Infer#{rpc_action_name_pascal}Result<
              Fields extends Readonly<#{rpc_action_name_pascal}Fields>,
            > = InferResult<#{schema_ref}, Fields>#{null_suffix};
            """
          end

        prepend_schema_def.(result)

      {:read, false} ->
        result =
          if ActionIntrospection.action_supports_pagination?(action) do
            metadata_type =
              MetadataTypes.generate_action_metadata_type(
                resource,
                action,
                rpc_action,
                rpc_action_name_pascal
              )

            has_metadata =
              MetadataTypes.metadata_enabled?(
                MetadataTypes.exposed_metadata_fields(resource, rpc_action)
              )

            fields_type = """
            export type #{rpc_action_name_pascal}Fields = #{unified_field_selection_ref(schema_ref, rpc_action)}[];
            #{metadata_type}
            """

            pagination_type =
              if ActionIntrospection.action_requires_pagination?(action) do
                PaginationTypes.generate_pagination_result_type(
                  resource,
                  action,
                  rpc_action_name_pascal,
                  schema_ref,
                  has_metadata
                )
              else
                PaginationTypes.generate_conditional_pagination_result_type(
                  resource,
                  action,
                  rpc_action_name_pascal,
                  schema_ref,
                  has_metadata
                )
              end

            fields_type <> "\n" <> pagination_type
          else
            metadata_type =
              MetadataTypes.generate_action_metadata_type(
                resource,
                action,
                rpc_action,
                rpc_action_name_pascal
              )

            has_metadata =
              MetadataTypes.metadata_enabled?(
                MetadataTypes.exposed_metadata_fields(resource, rpc_action)
              )

            if has_metadata do
              """
              export type #{rpc_action_name_pascal}Fields = #{unified_field_selection_ref(schema_ref, rpc_action)}[];
              #{metadata_type}
              export type Infer#{rpc_action_name_pascal}Result<
                Fields extends Readonly<#{rpc_action_name_pascal}Fields>,
                MetadataFields extends ReadonlyArray<keyof #{rpc_action_name_pascal}Metadata> = []
              > = Array<InferResult<#{schema_ref}, Fields> & Pick<#{rpc_action_name_pascal}Metadata, MetadataFields[number]>>;
              """
            else
              """
              export type #{rpc_action_name_pascal}Fields = #{unified_field_selection_ref(schema_ref, rpc_action)}[];
              export type Infer#{rpc_action_name_pascal}Result<
                Fields extends Readonly<#{rpc_action_name_pascal}Fields>,
              > = Array<InferResult<#{schema_ref}, Fields>>;
              """
            end
          end

        prepend_schema_def.(result)

      {action_type, _} when action_type in [:create, :update] ->
        metadata_type =
          MetadataTypes.generate_action_metadata_type(
            resource,
            action,
            rpc_action,
            rpc_action_name_pascal
          )

        has_metadata =
          MetadataTypes.metadata_enabled?(
            MetadataTypes.exposed_metadata_fields(resource, rpc_action)
          )

        result =
          if has_metadata do
            """
            export type #{rpc_action_name_pascal}Fields = #{unified_field_selection_ref(schema_ref, rpc_action)}[];
            #{metadata_type}
            export type Infer#{rpc_action_name_pascal}Result<
              Fields extends Readonly<#{rpc_action_name_pascal}Fields> | undefined,
              MetadataFields extends ReadonlyArray<keyof #{rpc_action_name_pascal}Metadata> = []
            > = InferResult<#{schema_ref}, Fields>;
            """
          else
            """
            export type #{rpc_action_name_pascal}Fields = #{unified_field_selection_ref(schema_ref, rpc_action)}[];
            #{metadata_type}
            export type Infer#{rpc_action_name_pascal}Result<
              Fields extends Readonly<#{rpc_action_name_pascal}Fields> | undefined,
            > = InferResult<#{schema_ref}, Fields>;
            """
          end

        prepend_schema_def.(result)

      {:destroy, _} ->
        metadata_type =
          MetadataTypes.generate_action_metadata_type(
            resource,
            action,
            rpc_action,
            rpc_action_name_pascal
          )

        has_metadata =
          MetadataTypes.metadata_enabled?(
            MetadataTypes.exposed_metadata_fields(resource, rpc_action)
          )

        if has_metadata do
          """
          #{metadata_type}
          export type Infer#{rpc_action_name_pascal}Result<
            MetadataFields extends ReadonlyArray<keyof #{rpc_action_name_pascal}Metadata> = []
          > = {};
          """
        else
          metadata_type
        end

      {:action, _} ->
        case ActionIntrospection.action_returns_field_selectable_type?(action) do
          {:ok, type, value} when type in [:resource, :array_of_resource] ->
            target_resource_name = build_resource_type_name(value)

            if type == :array_of_resource do
              """
              export type #{rpc_action_name_pascal}Fields = #{unified_field_selection_ref("#{target_resource_name}ResourceSchema", rpc_action)}[];

              export type Infer#{rpc_action_name_pascal}Result<
                Fields extends Readonly<#{rpc_action_name_pascal}Fields> | undefined,
              > = Array<InferResult<#{target_resource_name}ResourceSchema, Fields>>;
              """
            else
              """
              export type #{rpc_action_name_pascal}Fields = #{unified_field_selection_ref("#{target_resource_name}ResourceSchema", rpc_action)}[];

              export type Infer#{rpc_action_name_pascal}Result<
                Fields extends Readonly<#{rpc_action_name_pascal}Fields> | undefined,
              > = InferResult<#{target_resource_name}ResourceSchema, Fields>;
              """
            end

          {:ok, type, value} when type in [:typed_map, :array_of_typed_map] ->
            typed_map_schema = build_map_type(value)

            if type == :array_of_typed_map do
              """
              export type #{rpc_action_name_pascal}Fields = #{unified_field_selection_ref(typed_map_schema, rpc_action)}[];

              export type Infer#{rpc_action_name_pascal}Result<
                Fields extends Readonly<#{rpc_action_name_pascal}Fields> | undefined,
              > = Array<InferResult<#{typed_map_schema}, Fields>>;
              """
            else
              """
              export type #{rpc_action_name_pascal}Fields = #{unified_field_selection_ref(typed_map_schema, rpc_action)}[];

              export type Infer#{rpc_action_name_pascal}Result<
                Fields extends Readonly<#{rpc_action_name_pascal}Fields> | undefined,
              > = InferResult<#{typed_map_schema}, Fields>;
              """
            end

          {:ok, :typed_struct, {module, fields}} ->
            field_name_mappings =
              if Code.ensure_loaded?(module) and
                   function_exported?(module, :typescript_field_names, 0) do
                module.typescript_field_names()
              else
                nil
              end

            typed_map_schema = build_map_type(fields, nil, field_name_mappings)

            """
            export type #{rpc_action_name_pascal}Fields = #{unified_field_selection_ref(typed_map_schema, rpc_action)}[];

            export type Infer#{rpc_action_name_pascal}Result<
              Fields extends Readonly<#{rpc_action_name_pascal}Fields> | undefined,
            > = InferResult<#{typed_map_schema}, Fields>;
            """

          {:ok, :array_of_typed_struct, {module, fields}} ->
            field_name_mappings =
              if Code.ensure_loaded?(module) and
                   function_exported?(module, :typescript_field_names, 0) do
                module.typescript_field_names()
              else
                nil
              end

            typed_map_schema = build_map_type(fields, nil, field_name_mappings)

            """
            export type #{rpc_action_name_pascal}Fields = #{unified_field_selection_ref(typed_map_schema, rpc_action)}[];

            export type Infer#{rpc_action_name_pascal}Result<
              Fields extends Readonly<#{rpc_action_name_pascal}Fields> | undefined,
            > = Array<InferResult<#{typed_map_schema}, Fields>>;
            """

          {:ok, :unconstrained_map, _} ->
            """
            export type Infer#{rpc_action_name_pascal}Result = Record<string, any>;
            """

          {:ok, :array_of_unconstrained_map, _} ->
            """
            export type Infer#{rpc_action_name_pascal}Result = Array<Record<string, any>>;
            """

          _ ->
            cond do
              custom_type_fields = ActionIntrospection.action_returns_custom_type(action) ->
                custom_type_result_types(action, rpc_action_name_pascal, custom_type_fields)

              action.returns ->
                primitive_result_type(action, rpc_action_name_pascal)

              true ->
                """
                export type Infer#{rpc_action_name_pascal}Result = {};
                """
            end
        end
    end
  end

  # A generic action returning a custom type with declared fields (or an array
  # of one): an optional selection of its sub-fields, the bare type without it
  # (also when the result type is used without a type argument, as in 0.19.3).
  defp custom_type_result_types(action, rpc_action_name_pascal, fields) do
    formatter = AshTypescript.Rpc.output_field_formatter()

    sub_field_names =
      Enum.map_join(fields, " | ", &~s("#{CustomTypeFields.client_name(&1, formatter)}"))

    return_type = TypeMapper.map_type(action.returns, [], :output)
    sub_fields = TypeMapper.custom_type_subfields(fields)

    """
    export type #{rpc_action_name_pascal}Fields = Array<#{sub_field_names}>;

    export type Infer#{rpc_action_name_pascal}Result<
      Fields extends Readonly<#{rpc_action_name_pascal}Fields> | undefined = undefined,
    > = InferCustomTypeResult<#{return_type}, #{sub_fields}, Fields>;
    """
  end

  defp primitive_result_type(action, rpc_action_name_pascal) do
    return_type =
      case action.returns do
        %Ash.Info.Manifest.Type{} = type ->
          TypeMapper.map_type(type, [], :output)

        _ ->
          get_ts_type(%{
            type: action.returns,
            constraints: Map.get(action, :constraints, [])
          })
      end

    """
    export type Infer#{rpc_action_name_pascal}Result = #{return_type};
    """
  end

  # Emits explicit F/S type arguments only when a flag is disabled, keeping
  # default output byte-identical for unaffected actions. Nested envelope
  # gating is flags-only, so this reads the raw enable flags rather than
  # supports_filtering/supports_sorting (which also encode the read/get gate).
  defp unified_field_selection_ref(schema_ref, rpc_action) do
    enable_filter? = Map.get(rpc_action, :enable_filter?, true)
    enable_sort? = Map.get(rpc_action, :enable_sort?, true)

    case {enable_filter?, enable_sort?} do
      {true, true} -> "UnifiedFieldSelection<#{schema_ref}>"
      {f, s} -> "UnifiedFieldSelection<#{schema_ref}, #{f}, #{s}>"
    end
  end
end
