# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Codegen.TypeAliasesTest.Types.Stage do
  @moduledoc false
  # An enum used only in a declared field's spec.
  use Ash.Type.Enum, values: [:draft, :live]
end

defmodule AshTypescript.Codegen.TypeAliasesTest.Types.Stamp do
  @moduledoc false
  # A NewType over a primitive with an alias, used only in a declared field's
  # spec: it renders as its kind's alias (`UtcDateTimeUsec`).
  use Ash.Type.NewType, subtype_of: :utc_datetime_usec
end

defmodule AshTypescript.Codegen.TypeAliasesTest.Types.Window do
  @moduledoc false
  # A map-storage custom type whose declared fields are its only use of their
  # types.
  use Ash.Type

  @impl true
  def storage_type(_), do: :map

  @impl true
  def cast_input(value, _), do: {:ok, value}

  @impl true
  def cast_stored(value, _), do: {:ok, value}

  @impl true
  def dump_to_native(value, _), do: {:ok, value}

  def typescript_type_name, do: "Window"

  def typescript_fields do
    [
      opens_on: [type: :date],
      stage: [type: AshTypescript.Codegen.TypeAliasesTest.Types.Stage],
      stamped_at: [type: AshTypescript.Codegen.TypeAliasesTest.Types.Stamp]
    ]
  end
end

defmodule AshTypescript.Codegen.TypeAliasesTest do
  use ExUnit.Case, async: true

  alias Ash.Info.Manifest.Generator.TypeResolver
  alias AshTypescript.Codegen.TypeAliases
  alias AshTypescript.Codegen.TypeAliasesTest.Types
  alias AshTypescript.Codegen.TypeMapper
  alias AshTypescript.TypeSystem.CustomTypeFields

  # Only a unique key into the hand-built lookup below. Alias generation never
  # loads or introspects the resource module, so no real module is needed.
  @vector_resource __MODULE__.VectorFixture

  describe "generate_ash_type_aliases for calculation arguments" do
    test "discovers types from calculation arguments" do
      # Todo has a :filtered_data calculation with arguments using Ash.Type.Date and Ash.Type.UUID
      # These types should be discovered and generate type aliases

      resources = [AshTypescript.Test.Todo]

      result = TypeAliases.generate_ash_type_aliases(resources)

      # Ash.Type.UUID should generate a UUID type alias
      assert result =~ "export type UUID = string;"

      # Ash.Type.Date should generate an AshDate type alias
      assert result =~ "export type AshDate = string;"
    end

    test "discovers types from both calculation return type and arguments" do
      # This tests that we collect types from:
      # 1. The calculation's return type
      # 2. The calculation's argument types

      resources = [AshTypescript.Test.TodoMetadata]

      result = TypeAliases.generate_ash_type_aliases(resources)

      # TodoMetadata has calculations with various argument types
      # The :adjusted_priority calculation has :float, :boolean, :integer arguments
      # These are primitive types so they don't generate aliases, but the function should not error

      # Verify the function executes successfully and returns a string
      assert is_binary(result)
    end

    test "handles calculations without arguments" do
      # Calculations without arguments should still work correctly

      resources = [AshTypescript.Test.TodoComment]

      result = TypeAliases.generate_ash_type_aliases(resources)

      # TodoComment has a :weighted_score calculation with no arguments
      # This should not cause any errors
      assert is_binary(result)
    end
  end

  describe "Ash.Type.Vector" do
    # Regression: reported in #76. `TypeMapper` and both schema generators mapped
    # Vector, but `TypeAliases` had no clause for it, so the catch-all reached
    # `raise_unsupported_type!/1` and any resource with a Vector attribute (e.g. a
    # pgvector embedding) failed codegen outright.
    test "does not raise for a resource with a Vector attribute" do
      result = TypeAliases.generate_ash_type_aliases([@vector_resource], vector_lookup())

      assert is_binary(result)
    end

    test "declares the AshVector alias" do
      result = TypeAliases.generate_ash_type_aliases([@vector_resource], vector_lookup())

      assert result =~ "export type AshVector = number[];"
    end
  end

  describe "declared fields of custom types" do
    # Regression: the `__customTypeFields` marker renders declared fields with
    # their aliases (`amount: Decimal`), so their types must be collected even
    # when nothing else in the app uses them.
    @declared_resource __MODULE__.DeclaredFixture

    test "Money's amount declares the Decimal alias" do
      result = aliases_for(AshMoney.Types.Money)

      assert result =~ "export type Money = "
      assert result =~ "export type Decimal = string;"
    end

    test "a config entry's fields declare their aliases" do
      result = aliases_for(AshTypescript.Test.ThirdParty.Coordinates)

      assert result =~ "export type AshDate = string;"
      assert result =~ "export type UtcDateTimeUsec = string;"
      assert result =~ "export type Decimal = string;"
    end

    test "typescript_fields/0 fields declare their aliases, enums and NewTypes included" do
      result = aliases_for(Types.Window)

      assert result =~ "export type AshDate = string;"
      assert Enum.sort(marker_aliases(Types.Window)) == ["AshDate", "DateTime"]
      assert_declared(result, marker_aliases(Types.Window))
    end

    test "every alias the marker renders is declared" do
      for type <- [AshMoney.Types.Money, AshTypescript.Test.ThirdParty.Coordinates, Types.Window] do
        assert_declared(aliases_for(type), marker_aliases(type))
      end
    end

    test "an array of a declared type declares its fields' aliases" do
      result = aliases_for({:array, AshMoney.Types.Money})

      assert result =~ "export type Decimal = string;"
    end

    test "a type without declared fields declares no field aliases" do
      result = aliases_for(AshTypescript.Test.GeoPoint)

      refute result =~ "export type Decimal"
    end

    # The capitalized type names the marker renders for `type`'s fields.
    defp marker_aliases(type) do
      ~r/\b[A-Z][A-Za-z]*\b/
      |> Regex.scan(TypeMapper.custom_type_subfields(CustomTypeFields.fields(type)))
      |> List.flatten()
      |> Enum.uniq()
    end

    defp assert_declared(result, names) do
      for name <- names do
        assert result =~ "export type #{name} = ", "#{name} is not declared"
      end
    end

    defp aliases_for(type) do
      lookup = %{
        @declared_resource => %Ash.Info.Manifest.Resource{
          module: @declared_resource,
          embedded?: false,
          fields: %{
            value: %Ash.Info.Manifest.Field{
              name: :value,
              kind: :attribute,
              type: TypeResolver.resolve(type, [])
            }
          }
        }
      }

      TypeAliases.generate_ash_type_aliases([@declared_resource], lookup)
    end
  end

  # A hand-built lookup keeps this focused on alias generation: adding a real
  # Vector attribute to a test resource would churn every generated artifact.
  defp vector_lookup do
    %{
      @vector_resource => %Ash.Info.Manifest.Resource{
        module: @vector_resource,
        embedded?: false,
        fields: %{
          embedding: %Ash.Info.Manifest.Field{
            name: :embedding,
            kind: :attribute,
            type: %Ash.Info.Manifest.Type{
              module: Ash.Type.Vector,
              kind: :vector,
              name: "Vector"
            }
          }
        }
      }
    }
  end
end
