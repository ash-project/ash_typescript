# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.TypeSystem.CustomTypeFieldsTest do
  @moduledoc """
  The declared fields of map-like custom types: the four sources in 0.20's
  precedence, the scalar check, client names and request name resolution.
  """
  # Some tests change the global `custom_type_fields` config.
  use ExUnit.Case, async: false

  alias Ash.Info.Manifest.Generator.TypeResolver

  alias AshTypescript.Test.{
    BrandPalette,
    CompositePoint,
    CustomIdentifier,
    GeoPoint,
    GridPoint,
    Palette,
    PositiveMoney,
    PreciseCoordinates,
    SubfieldSummary
  }

  alias AshTypescript.Test.ThirdParty.Coordinates
  alias AshTypescript.TypeSystem.CustomTypeFields

  import AshTypescript.Test.TestHelpers, only: [with_application_config: 2]

  defmodule ScalarWithTypescriptFields do
    @moduledoc false
    use Ash.Type

    @impl true
    def storage_type(_), do: :string

    @impl true
    def cast_input(value, _), do: {:ok, value}

    @impl true
    def cast_stored(value, _), do: {:ok, value}

    @impl true
    def dump_to_native(value, _), do: {:ok, value}

    def typescript_fields, do: [a: [type: :string]]
  end

  defmodule RaisingStorage do
    @moduledoc false
    # `storage_type/1` needs its real constraints and raises at the defaults.
    use Ash.Type

    @impl true
    def constraints, do: [storage_type: [type: :atom]]

    @impl true
    def storage_type(constraints), do: Keyword.fetch!(constraints, :storage_type)

    @impl true
    def cast_input(value, _), do: {:ok, value}

    @impl true
    def cast_stored(value, _), do: {:ok, value}

    @impl true
    def dump_to_native(value, _), do: {:ok, value}

    def typescript_fields, do: [a: [type: :string]]
  end

  defmodule RaisingComposite do
    @moduledoc false
    # `composite?/1` raises at the default constraints; `composite_types/1`
    # raises always.
    use Ash.Type

    @impl true
    def constraints, do: [parts: [type: :integer]]

    @impl true
    def storage_type(_), do: :string

    @impl true
    def composite?(constraints), do: Keyword.fetch!(constraints, :parts) > 1

    @impl true
    def composite_types(_), do: raise("needs real constraints")

    @impl true
    def cast_input(value, _), do: {:ok, value}

    @impl true
    def cast_stored(value, _), do: {:ok, value}

    @impl true
    def dump_to_native(value, _), do: {:ok, value}
  end

  defmodule RaisingCompositeTypes do
    @moduledoc false
    # Map storage, composite, but `composite_types/1` raises.
    use Ash.Type

    @impl true
    def storage_type(_), do: :map

    @impl true
    def composite?(_), do: true

    @impl true
    def composite_types(_), do: raise("needs real constraints")

    @impl true
    def cast_input(value, _), do: {:ok, value}

    @impl true
    def cast_stored(value, _), do: {:ok, value}

    @impl true
    def dump_to_native(value, _), do: {:ok, value}
  end

  defmodule CompositeWithMapField do
    @moduledoc false
    use Ash.Type

    @impl true
    def storage_type(_), do: :map

    @impl true
    def composite?(_), do: true

    @impl true
    def composite_types(_),
      do: [{:x, :integer, []}, {:inner, :map, [fields: [a: [type: :string]]]}]

    @impl true
    def cast_input(value, _), do: {:ok, value}

    @impl true
    def cast_stored(value, _), do: {:ok, value}

    @impl true
    def dump_to_native(value, _), do: {:ok, value}
  end

  defmodule MalformedComposite do
    @moduledoc false
    use Ash.Type

    @impl true
    def storage_type(_), do: :map

    @impl true
    def composite?(_), do: true

    @impl true
    def composite_types(_), do: [{:x, :integer, []}, :bad]

    @impl true
    def cast_input(value, _), do: {:ok, value}

    @impl true
    def cast_stored(value, _), do: {:ok, value}

    @impl true
    def dump_to_native(value, _), do: {:ok, value}
  end

  defmodule MalformedTypescriptFields do
    @moduledoc false
    use Ash.Type

    @impl true
    def storage_type(_), do: :map

    @impl true
    def cast_input(value, _), do: {:ok, value}

    @impl true
    def cast_stored(value, _), do: {:ok, value}

    @impl true
    def dump_to_native(value, _), do: {:ok, value}

    def typescript_fields, do: [a: [allow_nil?: false]]
  end

  defmodule TypescriptFieldsWithClientNames do
    @moduledoc false
    use Ash.Type

    @impl true
    def storage_type(_), do: :map

    @impl true
    def cast_input(value, _), do: {:ok, value}

    @impl true
    def cast_stored(value, _), do: {:ok, value}

    @impl true
    def dump_to_native(value, _), do: {:ok, value}

    def typescript_fields do
      [
        a: [type: :string, client_name: "specA", description: "A", constraints: [max_length: 3]],
        b: [type: :string, client_name: "specB", description: nil]
      ]
    end

    def typescript_field_names, do: %{a: "namesA"}
  end

  defmodule CompositeWithMalformedTypescriptFields do
    @moduledoc false
    # Composite, but its `typescript_fields/0` (the source that applies) is
    # malformed: it declares nothing, and neither do NewTypes over it.
    use Ash.Type

    @impl true
    def storage_type(_), do: :map

    @impl true
    def composite?(_), do: true

    @impl true
    def composite_types(_), do: [{:x, :integer, []}]

    @impl true
    def cast_input(value, _), do: {:ok, value}

    @impl true
    def cast_stored(value, _), do: {:ok, value}

    @impl true
    def dump_to_native(value, _), do: {:ok, value}

    def typescript_fields, do: [a: [allow_nil?: false]]
  end

  defmodule NewGeoPoint do
    @moduledoc false
    use Ash.Type.NewType, subtype_of: AshTypescript.Test.GeoPoint
  end

  defmodule NewMalformed do
    @moduledoc false
    use Ash.Type.NewType,
      subtype_of:
        AshTypescript.TypeSystem.CustomTypeFieldsTest.CompositeWithMalformedTypescriptFields
  end

  defmodule OwnFieldsPalette do
    @moduledoc false
    # Its own typescript_fields/0 wins over Palette's.
    use Ash.Type.NewType, subtype_of: AshTypescript.Test.Palette

    def typescript_fields, do: [primary: [type: :string]]
  end

  defmodule NamedCoordinates do
    @moduledoc false
    # typescript_field_names/0 doesn't name a config entry's fields.
    use Ash.Type.NewType, subtype_of: AshTypescript.Test.ThirdParty.Coordinates

    def typescript_field_names, do: %{lat: "latitude"}
  end

  defmodule NamedGridPoint do
    @moduledoc false
    use Ash.Type.NewType, subtype_of: AshTypescript.Test.CompositePoint

    def typescript_field_names, do: %{x: "east"}
  end

  defmodule NamedComposite do
    @moduledoc false
    # Composite, with client names for both of its fields.
    use Ash.Type

    @impl true
    def storage_type(_), do: :map

    @impl true
    def composite?(_), do: true

    @impl true
    def composite_types(_), do: [{:x, :integer, []}, {:y, :integer, []}]

    @impl true
    def cast_input(value, _), do: {:ok, value}

    @impl true
    def cast_stored(value, _), do: {:ok, value}

    @impl true
    def dump_to_native(value, _), do: {:ok, value}

    def typescript_field_names, do: %{x: "ex", y: "why"}
  end

  defmodule NewNamedComposite do
    @moduledoc false
    use Ash.Type.NewType,
      subtype_of: AshTypescript.TypeSystem.CustomTypeFieldsTest.NamedComposite

    def typescript_field_names, do: %{x: "east"}
  end

  defmodule PlainPalette do
    @moduledoc false
    # No names of its own: Palette's apply.
    use Ash.Type.NewType, subtype_of: AshTypescript.Test.Palette
  end

  defmodule NestedPositiveMoney do
    @moduledoc false
    # A NewType over a NewType: Ash's subtype_of/1 is the innermost type.
    use Ash.Type.NewType, subtype_of: AshTypescript.Test.PositiveMoney
  end

  defmodule NewTypedMap do
    @moduledoc false
    use Ash.Type.NewType, subtype_of: :map, constraints: [fields: [a: [type: :string]]]
  end

  defmodule NewString do
    @moduledoc false
    use Ash.Type.NewType, subtype_of: :string
  end

  defp names(fields), do: Enum.map(fields, & &1.name)
  defp field(fields, name), do: Enum.find(fields, &(&1.name == name))

  defp with_custom_type_fields(entries, fun),
    do: with_application_config([{:ash_typescript, :custom_type_fields, entries}], fun)

  describe "fields/1 and source/1" do
    test "Money declares currency and amount" do
      fields = CustomTypeFields.fields(AshMoney.Types.Money)

      assert names(fields) == [:currency, :amount]
      assert Enum.all?(fields, &(&1.allow_nil? == false))
      assert field(fields, :currency).type.kind == :string
      assert field(fields, :amount).type.kind == :decimal
      assert Enum.all?(fields, &is_nil(&1.client_name))
      assert CustomTypeFields.source(AshMoney.Types.Money) == :builtin
    end

    test "typescript_fields with typescript_field_names" do
      fields = CustomTypeFields.fields(Palette)

      assert names(fields) == [:primary, :accent]
      assert field(fields, :accent).client_name == "accentColor"
      assert field(fields, :primary).client_name == nil
      assert field(fields, :primary).allow_nil? == false
      assert field(fields, :accent).allow_nil? == true
      assert CustomTypeFields.source(Palette) == :typescript_fields
    end

    test "typescript_field_names/0 wins over a typescript_fields/0 spec's client_name, as in 0.20" do
      fields = CustomTypeFields.fields(TypescriptFieldsWithClientNames)

      assert names(fields) == [:a, :b]
      assert field(fields, :a).client_name == "namesA"
      assert field(fields, :b).client_name == "specB"
      assert field(fields, :a).type.constraints == [max_length: 3]
    end

    test "config entry" do
      fields = CustomTypeFields.fields(Coordinates)

      assert names(fields) == [:lat, :lng, :recorded_on, :recorded_at, :source, :accuracy]
      assert field(fields, :accuracy).client_name == "accuracyMeters"
      assert field(fields, :lat).allow_nil? == false
      assert field(fields, :source).allow_nil? == true
      assert field(fields, :recorded_on).type.kind == TypeResolver.resolve(:date, []).kind
      assert field(fields, :recorded_at).type.kind == :utc_datetime_usec
      assert CustomTypeFields.source(Coordinates) == :config
    end

    test "composite_types" do
      fields = CustomTypeFields.fields(CompositePoint)

      assert names(fields) == [:x, :y]
      assert Enum.all?(fields, &(&1.type.kind == :integer))
      assert Enum.all?(fields, &(&1.allow_nil? == false))
      assert CustomTypeFields.source(CompositePoint) == :composite
    end

    test "config wins over typescript_fields and builtin" do
      with_custom_type_fields(
        [
          {Palette, [primary: [type: :string]]},
          {AshMoney.Types.Money, [amount: [type: :decimal]]}
        ],
        fn ->
          assert names(CustomTypeFields.fields(Palette)) == [:primary]
          assert CustomTypeFields.source(Palette) == :config
          assert names(CustomTypeFields.fields(AshMoney.Types.Money)) == [:amount]
          assert CustomTypeFields.source(AshMoney.Types.Money) == :config
        end
      )
    end

    test "config fields default to nullable and carry their explicit client name only" do
      with_custom_type_fields([{Palette, [primary: [type: :string]]}], fn ->
        [primary] = CustomTypeFields.fields(Palette)

        assert primary.allow_nil? == true
        # typescript_field_names/0 names typescript_fields/0, not a config entry
        assert primary.client_name == nil
      end)
    end

    test "undeclared map-like types are not declared" do
      assert CustomTypeFields.fields(GeoPoint) == nil
      assert CustomTypeFields.source(GeoPoint) == nil
      assert CustomTypeFields.fields(AshTypescript.Test.Todo.ColorPalette) == nil
    end

    test "scalar types are not declared" do
      assert CustomTypeFields.fields(CustomIdentifier) == nil
      assert CustomTypeFields.fields(Ash.Type.String) == nil
    end

    test "typescript_fields on a scalar type is ignored" do
      assert CustomTypeFields.fields(ScalarWithTypescriptFields) == nil
      assert CustomTypeFields.source(ScalarWithTypescriptFields) == nil
    end

    test "composite with a non-scalar field declares nothing" do
      assert CustomTypeFields.fields(CompositeWithMapField) == nil
      assert CustomTypeFields.source(CompositeWithMapField) == nil
      assert CustomTypeFields.non_scalar_fields(CompositeWithMapField) == [:inner]
    end

    test "malformed composite_types declare nothing" do
      assert CustomTypeFields.fields(MalformedComposite) == nil
      assert CustomTypeFields.non_scalar_fields(MalformedComposite) == []
    end

    test "malformed typescript_fields declare nothing" do
      assert CustomTypeFields.fields(MalformedTypescriptFields) == nil
      assert CustomTypeFields.source(MalformedTypescriptFields) == nil
    end

    test "malformed config entries declare nothing and don't fall through" do
      for specs <- [
            [],
            [primary: [allow_nil?: false]],
            [primary: [type: :string], primary: [type: :string]],
            [primary: [type: :string, unknown: true]],
            [primary: [type: :string, client_name: :atom_name]],
            [primary: [type: :string, allow_nil?: "no"]],
            [primary: [type: :string, constraints: :bad]],
            [{"primary", [type: :string]}],
            :not_a_list
          ] do
        with_custom_type_fields([{Palette, specs}], fn ->
          assert CustomTypeFields.fields(Palette) == nil, inspect(specs)
          assert CustomTypeFields.source(Palette) == nil, inspect(specs)
        end)
      end
    end

    test "a config entry for a type that isn't map-like declares nothing" do
      with_custom_type_fields([{CustomIdentifier, [a: [type: :string]]}], fn ->
        assert CustomTypeFields.fields(CustomIdentifier) == nil
      end)
    end

    test "config entries that aren't {module, specs} tuples are skipped" do
      with_custom_type_fields([:nope, {Palette, [primary: [type: :string]]}], fn ->
        assert names(CustomTypeFields.fields(Palette)) == [:primary]
      end)
    end
  end

  describe "NewTypes" do
    test "a NewType over Money inherits the built-in fields, not the composite ones" do
      fields = CustomTypeFields.fields(PositiveMoney)

      assert names(fields) == [:currency, :amount]
      assert Enum.all?(fields, &(&1.allow_nil? == false and is_nil(&1.client_name)))
      assert CustomTypeFields.source(PositiveMoney) == :builtin
    end

    test "a NewType over a typescript_fields type inherits them; its own names win" do
      fields = CustomTypeFields.fields(BrandPalette)

      assert names(fields) == [:primary, :accent]
      assert field(fields, :primary).client_name == nil
      assert field(fields, :accent).client_name == "highlight"
      assert field(fields, :primary).allow_nil? == false
      assert CustomTypeFields.source(BrandPalette) == :typescript_fields
    end

    test "a NewType over a config-declared type inherits the entry, named by it only" do
      assert names(CustomTypeFields.fields(PreciseCoordinates)) ==
               names(CustomTypeFields.fields(Coordinates))

      fields = CustomTypeFields.fields(NamedCoordinates)

      assert field(fields, :lat).client_name == nil
      assert field(fields, :accuracy).client_name == "accuracyMeters"
      assert CustomTypeFields.source(NamedCoordinates) == :config
    end

    test "a NewType over a composite type has its composite_types, its own names winning" do
      assert names(CustomTypeFields.fields(GridPoint)) == [:x, :y]
      assert CustomTypeFields.source(GridPoint) == :composite

      fields = CustomTypeFields.fields(NamedGridPoint)

      assert field(fields, :x).client_name == "east"
      assert field(fields, :y).client_name == nil
    end

    test "a NewType keeps the subtype's names it doesn't rename" do
      fields = CustomTypeFields.fields(NewNamedComposite)

      assert field(fields, :x).client_name == "east"
      assert field(fields, :y).client_name == "why"

      fields = CustomTypeFields.fields(PlainPalette)

      assert field(fields, :primary).client_name == nil
      assert field(fields, :accent).client_name == "accentColor"
    end

    test "a NewType over a NewType inherits from the innermost type" do
      assert names(CustomTypeFields.fields(NestedPositiveMoney)) == [:currency, :amount]
      assert CustomTypeFields.source(NestedPositiveMoney) == :builtin
    end

    test "the NewType's own typescript_fields/0 or config entry wins" do
      assert names(CustomTypeFields.fields(OwnFieldsPalette)) == [:primary]

      with_custom_type_fields([{PositiveMoney, [amount: [type: :decimal]]}], fn ->
        assert names(CustomTypeFields.fields(PositiveMoney)) == [:amount]
        assert CustomTypeFields.source(PositiveMoney) == :config
      end)
    end

    test "a NewType over a type without declared fields declares none" do
      assert CustomTypeFields.fields(NewGeoPoint) == nil
      assert CustomTypeFields.fields(NewString) == nil
      assert CustomTypeFields.fields(NewTypedMap) == nil
    end

    test "a subtype's malformed source declares nothing and doesn't fall through" do
      assert CustomTypeFields.fields(CompositeWithMalformedTypescriptFields) == nil
      assert CustomTypeFields.fields(NewMalformed) == nil

      with_custom_type_fields([{Coordinates, [lat: [allow_nil?: false]]}], fn ->
        assert CustomTypeFields.fields(PreciseCoordinates) == nil
      end)
    end

    test "applicable_source/1 is the subtype's when the NewType has none of its own" do
      assert CustomTypeFields.applicable_source(BrandPalette) ==
               {:typescript_fields, Palette.typescript_fields()}

      assert CustomTypeFields.applicable_source(PositiveMoney) == :builtin
      assert {:config, [_ | _]} = CustomTypeFields.applicable_source(PreciseCoordinates)
      assert CustomTypeFields.applicable_source(GridPoint) == :composite

      assert CustomTypeFields.applicable_source(OwnFieldsPalette) ==
               {:typescript_fields, [primary: [type: :string]]}

      assert CustomTypeFields.inherited_from(BrandPalette) == Palette
      assert CustomTypeFields.inherited_from(PositiveMoney) == AshMoney.Types.Money
      assert CustomTypeFields.inherited_from(GridPoint) == nil
      assert CustomTypeFields.inherited_from(OwnFieldsPalette) == nil
      assert CustomTypeFields.inherited_from(Palette) == nil
    end

    test "non_scalar_fields/1 reads the inherited specs" do
      with_custom_type_fields(
        [
          {Coordinates,
           [lat: [type: :float], area: [type: :map, constraints: [fields: [a: [type: :string]]]]]}
        ],
        fn -> assert CustomTypeFields.non_scalar_fields(PreciseCoordinates) == [:area] end
      )
    end

    test "a config entry applies to a NewType over a map-like custom type only" do
      assert CustomTypeFields.config_target?(PositiveMoney)
      assert CustomTypeFields.config_target?(GridPoint)
      refute CustomTypeFields.config_target?(NewTypedMap)
      refute CustomTypeFields.config_target?(NewString)

      with_custom_type_fields([{NewTypedMap, [a: [type: :string]]}], fn ->
        assert CustomTypeFields.fields(NewTypedMap) == nil
      end)
    end

    test "declared?/1 and fields_of/1 follow a type reference to a NewType" do
      assert CustomTypeFields.declared?(TypeResolver.resolve(PositiveMoney, []))
      assert CustomTypeFields.declared?(TypeResolver.resolve_definition(PositiveMoney))
      assert CustomTypeFields.declared_or_array?(TypeResolver.resolve({:array, BrandPalette}, []))

      assert names(CustomTypeFields.fields_of(TypeResolver.resolve({:array, GridPoint}, []))) ==
               [:x, :y]

      refute CustomTypeFields.declared?(TypeResolver.resolve(NewGeoPoint, []))
      refute CustomTypeFields.declared?(TypeResolver.resolve(NewString, []))
    end

    test "a type reference to a NewType over a typed map is never declared, even with an entry" do
      with_custom_type_fields([{NewTypedMap, [a: [type: :string]]}], fn ->
        refute CustomTypeFields.declared?(TypeResolver.resolve(NewTypedMap, []))
      end)
    end
  end

  describe "spec_problems/1, applicable_source/1 and config_target?/1" do
    test "spec_problems/1 lists every problem in order, and nothing for well-formed specs" do
      assert CustomTypeFields.spec_problems(
               a: [type: :string, client_name: "x", description: nil, constraints: []],
               b: [type: :string, allow_nil?: false, description: "B"]
             ) == []

      assert CustomTypeFields.spec_problems([
               {:a, [allow_nil?: "no", other: 1]},
               {"b", [type: :string]},
               {:c, [:string]},
               {:a, [type: :string]},
               {:a, [type: :string]}
             ]) == [
               {:missing_type, :a},
               {:invalid_option, :a, :allow_nil?},
               {:unknown_option, :a, :other},
               {:malformed_spec, {"b", [type: :string]}},
               {:malformed_spec, {:c, [:string]}},
               {:duplicate, :a}
             ]

      assert CustomTypeFields.spec_problems([]) == [:empty]
      assert CustomTypeFields.spec_problems(:nope) == [:not_a_list]
    end

    test "applicable_source/1 follows 0.20's precedence" do
      assert {:typescript_fields, [_ | _]} = CustomTypeFields.applicable_source(Palette)
      assert CustomTypeFields.applicable_source(AshMoney.Types.Money) == :builtin
      assert CustomTypeFields.applicable_source(CompositePoint) == :composite
      assert CustomTypeFields.applicable_source(CustomIdentifier) == :composite
      assert {:config, [_ | _]} = CustomTypeFields.applicable_source(Coordinates)
    end

    test "config_target?/1 is Money or a map-like type" do
      assert CustomTypeFields.config_target?(AshMoney.Types.Money)
      assert CustomTypeFields.config_target?(Coordinates)
      refute CustomTypeFields.config_target?(CustomIdentifier)
      refute CustomTypeFields.config_target?(NoSuchModule)
    end

    test "config_target?/1 refuses Ash's own map-like types, which never resolve to a custom type" do
      refute CustomTypeFields.config_target?(Ash.Type.Map)
      refute CustomTypeFields.config_target?(Ash.Type.Struct)
    end
  end

  describe "non_scalar_fields/1" do
    test "lists the non-scalar fields of a config entry" do
      with_custom_type_fields(
        [
          {Coordinates,
           [lat: [type: :float], area: [type: :map, constraints: [fields: [a: [type: :string]]]]]}
        ],
        fn -> assert CustomTypeFields.non_scalar_fields(Coordinates) == [:area] end
      )
    end

    test "skips malformed specs" do
      with_custom_type_fields(
        [
          {Coordinates,
           [
             lat: [allow_nil?: false],
             lng: [type: :map, constraints: :bad],
             area: [type: :map, constraints: [fields: [a: [type: :string]]]],
             bad: :spec
           ]}
        ],
        fn -> assert CustomTypeFields.non_scalar_fields(Coordinates) == [:area] end
      )
    end

    test "is empty for types whose fields are all scalar, and for undeclared types" do
      assert CustomTypeFields.non_scalar_fields(Palette) == []
      assert CustomTypeFields.non_scalar_fields(Coordinates) == []
      assert CustomTypeFields.non_scalar_fields(CompositePoint) == []
      assert CustomTypeFields.non_scalar_fields(AshMoney.Types.Money) == []
      assert CustomTypeFields.non_scalar_fields(GeoPoint) == []
    end
  end

  describe "map_like?/1" do
    test "map storage and composite types are map-like" do
      assert CustomTypeFields.map_like?(Palette)
      assert CustomTypeFields.map_like?(GeoPoint)
      assert CustomTypeFields.map_like?(CompositePoint)
      # :money_with_currency storage, but composite at the default constraints
      assert CustomTypeFields.map_like?(AshMoney.Types.Money)
    end

    test "scalar types and non-types are not map-like" do
      refute CustomTypeFields.map_like?(CustomIdentifier)
      refute CustomTypeFields.map_like?(ScalarWithTypescriptFields)
      refute CustomTypeFields.map_like?(Ash.Type.String)
      refute CustomTypeFields.map_like?(NoSuchModule)
    end

    test "a callback raising at the default constraints counts as false" do
      refute CustomTypeFields.map_like?(RaisingStorage)
      refute CustomTypeFields.map_like?(RaisingComposite)
      assert CustomTypeFields.map_like?(RaisingCompositeTypes)

      assert CustomTypeFields.fields(RaisingStorage) == nil
      assert CustomTypeFields.fields(RaisingComposite) == nil
      assert CustomTypeFields.fields(RaisingCompositeTypes) == nil
      assert CustomTypeFields.non_scalar_fields(RaisingCompositeTypes) == []
      assert CustomTypeFields.scalar?(TypeResolver.resolve(RaisingStorage, []))
    end
  end

  describe "scalar?/1" do
    defp resolve(type, constraints \\ []), do: TypeResolver.resolve(type, constraints)

    test "scalars" do
      for type <- [
            resolve(:string),
            resolve(:float),
            resolve(:date),
            resolve({:array, :decimal}),
            resolve(AshTypescript.Test.Todo.Status),
            resolve(:atom, one_of: [:a, :b]),
            resolve(:map),
            resolve(:term),
            resolve(CustomIdentifier)
          ] do
        assert CustomTypeFields.scalar?(type), inspect(type)
      end
    end

    test "non-scalars" do
      for type <- [
            resolve(:map, fields: [a: [type: :string]]),
            resolve(:keyword, fields: [a: [type: :string]]),
            resolve(:struct, fields: [a: [type: :string]]),
            resolve(:tuple, fields: [a: [type: :string]]),
            resolve(:union, types: [a: [type: :string]]),
            resolve(AshTypescript.Test.SubfieldTag),
            resolve(:struct, instance_of: AshTypescript.Test.SubfieldTag),
            resolve({:array, Palette}),
            resolve(GeoPoint),
            resolve(Palette),
            resolve(SubfieldSummary)
          ] do
        refute CustomTypeFields.scalar?(type), inspect(type)
      end
    end
  end

  describe "declared?/1, declared_or_array?/1 and fields_of/1" do
    test "detect declared types on resolved types" do
      assert CustomTypeFields.declared?(resolve(Palette))
      assert CustomTypeFields.declared?(resolve(AshMoney.Types.Money))
      refute CustomTypeFields.declared?(resolve(GeoPoint))
      refute CustomTypeFields.declared?(resolve({:array, CompositePoint}))
      refute CustomTypeFields.declared?(resolve(SubfieldSummary))
      refute CustomTypeFields.declared?(nil)
      refute CustomTypeFields.declared?(:not_a_type)

      assert CustomTypeFields.declared_or_array?(resolve({:array, CompositePoint}))
      assert CustomTypeFields.declared_or_array?(resolve(CompositePoint))
      refute CustomTypeFields.declared_or_array?(resolve({:array, GeoPoint}))
      refute CustomTypeFields.declared_or_array?(resolve(:string))
      refute CustomTypeFields.declared_or_array?(nil)
    end

    test "fields_of/1 reads the type's or its items' fields" do
      assert names(CustomTypeFields.fields_of(resolve(Palette))) == [:primary, :accent]
      assert names(CustomTypeFields.fields_of(resolve({:array, CompositePoint}))) == [:x, :y]
      assert CustomTypeFields.fields_of(resolve(GeoPoint)) == nil
      assert CustomTypeFields.fields_of(resolve(:string)) == nil
    end

    # One array level, as declared_or_array?/1: the generated types and the
    # selector only handle an array of a declared type.
    test "an array of arrays of a declared type isn't declared" do
      type = resolve({:array, {:array, AshMoney.Types.Money}})

      refute CustomTypeFields.declared_or_array?(type)
      assert CustomTypeFields.fields_of(type) == nil
    end
  end

  describe "client_name/2" do
    test "an explicit client name wins over the formatter" do
      fields = CustomTypeFields.fields(Palette)

      assert CustomTypeFields.client_name(field(fields, :accent), :pascal_case) == "accentColor"
      assert CustomTypeFields.client_name(field(fields, :primary), :pascal_case) == "Primary"
    end

    test "the formatter names fields without an explicit client name" do
      fields = CustomTypeFields.fields(Coordinates)

      assert CustomTypeFields.client_name(field(fields, :recorded_on), :camel_case) ==
               "recordedOn"

      assert CustomTypeFields.client_name(field(fields, :accuracy), :camel_case) ==
               "accuracyMeters"
    end
  end

  describe "resolve_requested/3" do
    test "resolves client names only, as 0.20 does" do
      fields = CustomTypeFields.fields(Palette)

      assert CustomTypeFields.resolve_requested("accentColor", fields, :camel_case) == :accent
      assert CustomTypeFields.resolve_requested("primary", fields, :camel_case) == :primary
      # the raw name of a field with an explicit client name is no client name
      assert CustomTypeFields.resolve_requested("accent", fields, :camel_case) == "accent"

      coords = CustomTypeFields.fields(Coordinates)
      assert CustomTypeFields.resolve_requested("recordedOn", coords, :camel_case) == :recorded_on
    end

    test "unknown names stay strings and create no atom" do
      fields = CustomTypeFields.fields(Palette)
      name = "nopeSubfield#{System.unique_integer([:positive])}"

      assert_raise ArgumentError, fn -> String.to_existing_atom(name) end
      assert CustomTypeFields.resolve_requested(name, fields, :camel_case) == name
      assert_raise ArgumentError, fn -> String.to_existing_atom(name) end

      assert CustomTypeFields.resolve_requested("nope", fields, :camel_case) == "nope"
    end

    test "an existing atom that is no field stays a string" do
      fields = CustomTypeFields.fields(Palette)

      # :label exists as an atom, but Palette has no such field
      assert CustomTypeFields.resolve_requested("label", fields, :camel_case) == "label"
    end

    test "atoms pass through" do
      fields = CustomTypeFields.fields(Palette)

      assert CustomTypeFields.resolve_requested(:primary, fields, :camel_case) == :primary
    end
  end
end
