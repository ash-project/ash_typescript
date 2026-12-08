# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.StructArgumentTest do
  @moduledoc """
  Tests for struct argument handling in TypeScript code generation.

  This tests the scenario where an action has an argument with type `Ash.Type.Struct` and
  `instance_of` constraint pointing to an Ash resource. The TypeScript input type
  should be generated as `ResourceInputSchema` (not `ResourceSchema` which includes
  metadata fields). Casting the map to the struct is tested in ash_rpc
  (complex_input_test.exs).
  """
  use ExUnit.Case, async: true

  alias AshTypescript.Codegen.TypeMapper

  describe "TypeScript type generation for struct arguments" do
    test "get_ts_input_type generates InputSchema for struct with instance_of pointing to Ash resource" do
      # Create a mock argument with struct type pointing to User resource
      arg = %{
        type: Ash.Type.Struct,
        constraints: [instance_of: AshTypescript.Test.User]
      }

      ts_type = TypeMapper.get_ts_input_type(arg)

      assert ts_type == "UserInputSchema"
    end

    test "get_ts_input_type generates Array<InputSchema> for array of struct with instance_of" do
      arg = %{
        type: {:array, Ash.Type.Struct},
        constraints: [items: [instance_of: AshTypescript.Test.User]]
      }

      ts_type = TypeMapper.get_ts_input_type(arg)

      assert ts_type == "Array<UserInputSchema>"
    end

    test "get_ts_input_type uses get_ts_type for embedded resources" do
      # For embedded resources, get_ts_input_type should still generate InputSchema
      arg = %{
        type: AshTypescript.Test.TodoMetadata,
        constraints: []
      }

      ts_type = TypeMapper.get_ts_input_type(arg)

      # Embedded resources should get InputSchema
      assert ts_type == "TodoMetadataInputSchema"
    end
  end

  describe "Reachability discovers struct argument resources" do
    test "find_struct_argument_resources finds resources used as struct arguments" do
      resources =
        AshTypescript.Codegen.TypeDiscovery.find_struct_argument_resources(
          AshTypescript.manifest()
        )

      # `assign_to_user`'s `assignee` argument
      assert AshTypescript.Test.User in resources
      # Embedded resources get their input schema as embedded resources
      # (`find_embedded_resources/1`), not as struct arguments.
      refute AshTypescript.Test.TodoMetadata in resources
    end
  end

  describe "ResourceSchemas generates InputSchema for struct argument resources" do
    test "the InputSchema of a struct argument resource" do
      schemas =
        AshTypescript.Codegen.ResourceSchemas.generate_all_schemas_for_resources(
          [AshTypescript.Test.User],
          [AshTypescript.Test.User],
          [AshTypescript.Test.User]
        )

      [input_schema] = Regex.run(~r/export type UserInputSchema = \{.*?\n\};/s, schemas)

      assert input_schema =~ "export type UserInputSchema"
      assert input_schema =~ "name"
      assert input_schema =~ "email"
      # Should not include metadata fields
      refute input_schema =~ "__type"
      refute input_schema =~ "__primitiveFields"
    end
  end
end
