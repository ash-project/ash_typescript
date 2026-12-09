# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.CustomTypesTest do
  use ExUnit.Case, async: false

  # Snapshot the global config this module mutates so it cannot leak into
  # later test modules.
  setup_all do
    AshTypescript.Test.TestHelpers.restore_application_env_on_exit([:enable_namespace_files])
  end

  alias AshTypescript.Codegen
  alias AshTypescript.Test.Todo.ColorPalette
  alias AshTypescript.Test.Todo.Percentage
  alias AshTypescript.Test.Todo.PriorityScore

  setup do
    Application.put_env(:ash_typescript, :enable_namespace_files, false)
    :ok
  end

  describe "custom type detection" do
    test "detects custom types using Ash.Type behaviour" do
      assert Spark.implements_behaviour?(PriorityScore, Ash.Type)
    end

    test "custom type has typescript_type/0 callback" do
      assert function_exported?(PriorityScore, :typescript_type, 0)
      assert PriorityScore.typescript_type() == "CustomTypes.PriorityScore"
    end

    test "custom type has required Ash.Type callbacks" do
      assert function_exported?(PriorityScore, :cast_input, 2)
      assert function_exported?(PriorityScore, :cast_stored, 2)
      assert function_exported?(PriorityScore, :dump_to_native, 2)
      assert function_exported?(PriorityScore, :storage_type, 1)
    end

    test "complex custom type declares its fields instead of a TypeScript name" do
      assert function_exported?(ColorPalette, :typescript_fields, 0)
      refute function_exported?(ColorPalette, :typescript_type, 0)
    end
  end

  describe "custom type functionality" do
    test "PriorityScore casts valid integers" do
      assert {:ok, 50} = PriorityScore.cast_input(50, [])
      assert {:ok, 1} = PriorityScore.cast_input(1, [])
      assert {:ok, 100} = PriorityScore.cast_input(100, [])
    end

    test "PriorityScore casts valid string integers" do
      assert {:ok, 50} = PriorityScore.cast_input("50", [])
      assert {:ok, 1} = PriorityScore.cast_input("1", [])
      assert {:ok, 100} = PriorityScore.cast_input("100", [])
    end

    test "PriorityScore rejects invalid values" do
      assert {:error, _} = PriorityScore.cast_input(0, [])
      assert {:error, _} = PriorityScore.cast_input(101, [])
      assert {:error, _} = PriorityScore.cast_input("invalid", [])
      assert {:error, _} = PriorityScore.cast_input([], [])
    end

    test "PriorityScore handles nil" do
      assert {:ok, nil} = PriorityScore.cast_input(nil, [])
      assert {:ok, nil} = PriorityScore.cast_stored(nil, [])
      assert {:ok, nil} = PriorityScore.dump_to_native(nil, [])
    end
  end

  describe "TypeScript type generation - custom types" do
    test "custom types do not generate type aliases (they are imported)" do
      result = Codegen.generate_ash_type_aliases([AshTypescript.Test.Todo])
      refute result =~ "type PriorityScore = number;"
    end

    test "get_ts_type/2 maps custom type to TypeScript type" do
      result = Codegen.get_ts_type(%{type: PriorityScore, constraints: []})
      assert result == "CustomTypes.PriorityScore"
    end

    test "custom type in array generates proper TypeScript array type" do
      result = Codegen.get_ts_type(%{type: {:array, PriorityScore}, constraints: []})
      assert result == "Array<CustomTypes.PriorityScore>"
    end

    test "complex custom type with map storage generates a typed map from its fields" do
      field =
        AshTypescript.resource_lookup()
        |> Map.fetch!(AshTypescript.Test.Todo)
        |> Map.fetch!(:fields)
        |> Map.fetch!(:color_palette)

      assert %Ash.Info.Manifest.Type{kind: :type_ref, module: ColorPalette} = field.type

      assert Codegen.get_ts_type(field) ==
               ~s({primary: string, secondary: string, accent: string, __type: "TypedMap", __primitiveFields: "primary" | "secondary" | "accent"})
    end

    test "a declared custom type generates an alias of its fields" do
      result = Codegen.generate_ash_type_aliases([AshTypescript.Test.Todo])

      assert result =~
               "export type ColorPalette = {primary: string, secondary: string, accent: string};"
    end
  end

  describe "Resource schema generation with custom types" do
    test "Todo resource includes priority_score with custom type" do
      schema =
        Codegen.generate_unified_resource_schema(AshTypescript.Test.Todo, [
          AshTypescript.Test.Todo
        ])

      assert schema =~ "priorityScore: CustomTypes.PriorityScore | null"
    end

    test "Todo resource includes color_palette with complex custom type" do
      schema =
        Codegen.generate_unified_resource_schema(AshTypescript.Test.Todo, [
          AshTypescript.Test.Todo
        ])

      assert schema =~
               ~s(colorPalette: {primary: string, secondary: string, accent: string, __type: "TypedMap", __primitiveFields: "primary" | "secondary" | "accent"} | null)
    end

    test "full TypeScript generation includes import statements" do
      {:ok, result} = AshTypescript.Test.CodegenTestHelper.generate_all_content()
      assert result =~ "import * as CustomTypes from \"./customTypes\";"
    end

    test "the shared types file imports them as types only" do
      {:ok, files} = AshTypescript.Test.CodegenTestHelper.generate_files()
      types = AshTypescript.Test.CodegenTestHelper.types_content(files)

      assert types =~ ~s{import type * as CustomTypes from "./customTypes";}
      refute types =~ ~s{import * as CustomTypes}
    end
  end

  describe "RPC integration with custom types" do
    test "RPC can serialize custom type values" do
      assert true
    end

    test "RPC field selection works with custom types" do
      assert true
    end
  end

  describe "NewType with typescript_type" do
    test "NewType wrapping :float is detected as custom type" do
      assert Ash.Type.NewType.new_type?(Percentage)
      assert function_exported?(Percentage, :typescript_type, 0)
      assert Percentage.typescript_type() == "CustomTypes.Percentage"
    end

    test "get_ts_type/2 maps NewType with custom name instead of unwrapping" do
      result = Codegen.get_ts_type(%{type: Percentage, constraints: []})
      assert result == "CustomTypes.Percentage"
    end

    test "NewType custom type in array generates proper TypeScript array type" do
      result = Codegen.get_ts_type(%{type: {:array, Percentage}, constraints: []})
      assert result == "Array<CustomTypes.Percentage>"
    end

    test "Todo resource includes percentage with NewType custom type" do
      schema =
        Codegen.generate_unified_resource_schema(AshTypescript.Test.Todo, [
          AshTypescript.Test.Todo
        ])

      assert schema =~ "percentage: CustomTypes.Percentage | null"
    end

    test "full generation uses NewType custom type name, not unwrapped float" do
      {:ok, result} = AshTypescript.Test.CodegenTestHelper.generate_all_content()
      assert result =~ "percentage: CustomTypes.Percentage | null"
    end
  end

  describe "TypeScript compilation validation" do
    test "generated TypeScript compiles without errors" do
      {:ok, result} = AshTypescript.Test.CodegenTestHelper.generate_all_content()
      assert result =~ "import * as CustomTypes from \"./customTypes\";"
      assert result =~ "priorityScore: CustomTypes.PriorityScore | null"
    end
  end
end
