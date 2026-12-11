# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.CustomTypeFieldSelectorTest.Types.NoNames do
  @moduledoc false
  # Map-storage types declaring fields with and without explicit client names,
  # for the error an unknown sub-field gives. Selected directly, never through
  # a resource. NoNames: `typescript_fields/0` alone.
  use Ash.Type

  @impl true
  def storage_type(_), do: :map

  @impl true
  def cast_input(value, _), do: {:ok, value}

  @impl true
  def cast_stored(value, _), do: {:ok, value}

  @impl true
  def dump_to_native(value, _), do: {:ok, value}

  def typescript_fields, do: [x: [type: :integer]]
end

defmodule AshTypescript.Rpc.CustomTypeFieldSelectorTest.Types.EmptyNames do
  @moduledoc false
  # `typescript_field_names/0` names no field: no explicit client name.
  use Ash.Type

  @impl true
  def storage_type(_), do: :map

  @impl true
  def cast_input(value, _), do: {:ok, value}

  @impl true
  def cast_stored(value, _), do: {:ok, value}

  @impl true
  def dump_to_native(value, _), do: {:ok, value}

  def typescript_fields, do: [x: [type: :integer]]
  def typescript_field_names, do: %{}
end

defmodule AshTypescript.Rpc.CustomTypeFieldSelectorTest.Types.OtherNames do
  @moduledoc false
  # `typescript_field_names/0` names no declared field: no explicit client name.
  use Ash.Type

  @impl true
  def storage_type(_), do: :map

  @impl true
  def cast_input(value, _), do: {:ok, value}

  @impl true
  def cast_stored(value, _), do: {:ok, value}

  @impl true
  def dump_to_native(value, _), do: {:ok, value}

  def typescript_fields, do: [x: [type: :integer]]
  def typescript_field_names, do: %{not_a_field: "notAField"}
end

defmodule AshTypescript.Rpc.CustomTypeFieldSelectorTest.Types.SpecClientName do
  @moduledoc false
  # A `typescript_fields/0` spec with its own `client_name`.
  use Ash.Type

  @impl true
  def storage_type(_), do: :map

  @impl true
  def cast_input(value, _), do: {:ok, value}

  @impl true
  def cast_stored(value, _), do: {:ok, value}

  @impl true
  def dump_to_native(value, _), do: {:ok, value}

  def typescript_fields, do: [x: [type: :integer, client_name: "xCoord"]]
end

defmodule AshTypescript.Rpc.CustomTypeFieldSelectorTest.Types.NamedComposite do
  @moduledoc false
  # Composite, its field named by `typescript_field_names/0`.
  use Ash.Type

  @impl true
  def storage_type(_), do: :map

  @impl true
  def cast_input(value, _), do: {:ok, value}

  @impl true
  def cast_stored(value, _), do: {:ok, value}

  @impl true
  def dump_to_native(value, _), do: {:ok, value}

  @impl true
  def composite?(_), do: true

  @impl true
  def composite_types(_), do: [{:x, :x, :integer, []}]

  def typescript_field_names, do: %{x: "xCoord"}
end

defmodule AshTypescript.Rpc.CustomTypeFieldSelectorTest.Types.Stage do
  @moduledoc false
  # An enum used only in a declared field's spec, so absent from the type lookup.
  use Ash.Type.Enum, values: [:draft, :live]
end

defmodule AshTypescript.Rpc.CustomTypeFieldSelectorTest.Types.WithEnum do
  @moduledoc false
  # A declared field typed by a named type outside the type lookup.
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
      status: [type: AshTypescript.Rpc.CustomTypeFieldSelectorTest.Types.Stage],
      tags: [type: {:array, :string}],
      label: [type: :string]
    ]
  end
end

defmodule AshTypescript.Rpc.CustomTypeFieldSelectorTest do
  @moduledoc """
  Field selection of map-like custom types with declared fields
  (`AshTypescript.TypeSystem.CustomTypeFields`), for every source of declared
  fields (`AshTypescript.Test.SubfieldSources`) in every position: the select,
  load and extraction template a nested selection produces, and the errors of
  invalid ones.
  """
  use ExUnit.Case, async: true

  alias Ash.Info.Manifest.Generator.TypeResolver
  alias AshTypescript.Rpc.CustomTypeFieldSelectorTest.Types
  alias AshTypescript.Rpc.FieldProcessing.FieldSelector
  alias AshTypescript.Rpc.LoadRestrictions
  alias AshTypescript.Rpc.RequestedFieldsProcessor
  alias AshTypescript.Test.{SubfieldItem, SubfieldSources, Todo}

  # The internal names of each source's `nested` selection, in order.
  @internal %{
    money: [:currency, :amount],
    palette: [:primary, :accent],
    coords: [:lat, :lng, :recorded_on, :recorded_at, :source, :accuracy],
    point: [:x, :y]
  }

  # The internal name of each source's `one` sub-field.
  @internal_one %{money: :amount, palette: :primary, coords: :lat, point: :x}

  # A NewType selects as its subtype does.
  @internal Map.merge(@internal, %{
              money_nt: @internal.money,
              palette_nt: @internal.palette,
              coords_nt: @internal.coords,
              point_nt: @internal.point
            })

  @internal_one Map.merge(@internal_one, %{
                  money_nt: @internal_one.money,
                  palette_nt: @internal_one.palette,
                  coords_nt: @internal_one.coords,
                  point_nt: @internal_one.point
                })

  # Processes wire-style (string) fields as the pipeline does.
  defp process(action, fields, opts \\ []), do: process_on(SubfieldItem, action, fields, opts)

  defp process_on(resource, action, fields, opts \\ []) do
    fields = RequestedFieldsProcessor.atomize_requested_fields(fields, resource)
    RequestedFieldsProcessor.process(resource, action, fields, nil, opts)
  end

  defp name(atom), do: to_string(atom)

  defp select_unknown(type) do
    catch_throw(
      FieldSelector.select_custom_type_fields(TypeResolver.resolve(type, []), ["nope"], [], %{})
    )
  end

  describe "attribute" do
    for source <- SubfieldSources.all() do
      @source source
      test "nested attribute: #{source.source}" do
        field = @source.field

        assert {:ok, {select, [], template}} =
                 process(:read, ["id", %{name(field) => @source.nested}])

        assert select == [:id, field]
        assert template == [:id, {field, @internal[@source.source]}]
      end

      test "single sub-field: #{source.source}" do
        field = @source.field

        assert {:ok, {_select, [], template}} =
                 process(:read, ["id", %{name(field) => [@source.one]}])

        assert template == [:id, {field, [@internal_one[@source.source]]}]
      end

      test "array: #{source.source}" do
        field = @source.array_field

        assert {:ok, {select, [], template}} =
                 process(:read, ["id", %{name(field) => [@source.one]}])

        assert select == [:id, field]
        assert template == [:id, {field, [@internal_one[@source.source]]}]
      end
    end
  end

  describe "calculation" do
    for source <- SubfieldSources.all() do
      @source source
      test "calculation loads the bare name: #{source.source}" do
        calc = @source.calculation

        assert {:ok, {[:id], load, template}} =
                 process(:read, ["id", %{name(calc) => @source.nested}])

        assert load == [calc]
        assert template == [:id, {calc, @internal[@source.source]}]
      end
    end
  end

  describe "calculation with arguments" do
    for source <- SubfieldSources.all() do
      @source source
      test "loads the calculation with its arguments: #{source.source}" do
        calc = @source.calculation_with_args
        array_calc = @source.array_calculation_with_args
        args = %{"pick" => "first"}

        assert {:ok, {[:id], load, template}} =
                 process(:read, [
                   "id",
                   %{name(calc) => %{"args" => args, "fields" => @source.nested}},
                   %{name(array_calc) => %{"args" => args, "fields" => [@source.one]}}
                 ])

        assert load == [{calc, %{"pick" => "first"}}, {array_calc, %{"pick" => "first"}}]

        assert template == [
                 :id,
                 {calc, @internal[@source.source]},
                 {array_calc, [@internal_one[@source.source]]}
               ]
      end

      test "bare without fields: #{source.source}" do
        calc = @source.calculation_with_args

        assert {:ok, {[:id], [{^calc, %{"pick" => "first"}}], [:id, ^calc]}} =
                 process(:read, ["id", %{name(calc) => %{"args" => %{"pick" => "first"}}}])
      end
    end
  end

  describe "aggregates" do
    for source <- SubfieldSources.all() do
      @source source
      test "aggregates: #{source.source}" do
        first = @source.first_aggregate
        list = @source.list_aggregate

        assert {:ok, {[:id], load, template}} =
                 process(:read, [
                   "id",
                   %{name(first) => [@source.one]},
                   %{name(list) => @source.nested}
                 ])

        assert load == [first, list]

        assert template == [
                 :id,
                 {first, [@internal_one[@source.source]]},
                 {list, @internal[@source.source]}
               ]
      end
    end
  end

  describe "nested positions" do
    for source <- SubfieldSources.all() do
      @source source
      test "typed map: #{source.source}" do
        field = @source.field

        assert {:ok, {[:details], [], template}} =
                 process(:read, [%{"details" => [%{name(field) => [@source.one]}, "note"]}])

        assert template == [details: [:note, {field, [@internal_one[@source.source]]}]]
      end

      test "typed struct: #{source.source}" do
        field = @source.field

        assert {:ok, {[:summary], [], template}} =
                 process(:read, [%{"summary" => [%{name(field) => @source.nested}]}])

        assert template == [summary: [{field, @internal[@source.source]}]]
      end

      test "union member: #{source.source}" do
        member = @source.member

        assert {:ok, {[:choice], [], [choice: [{key, sub_fields}]]}} =
                 process(:read, [%{"choice" => [%{name(member) => [@source.one]}]}])

        # The member keeps the name as requested (0.19.3's union template).
        assert key == name(member)
        assert sub_fields == [@internal_one[@source.source]]
      end

      test "embedded resource: #{source.source}" do
        field = @source.field

        assert {:ok, {[:tag], [], template}} =
                 process(:read, [%{"tag" => ["label", %{name(field) => [@source.one]}]}])

        assert template == [tag: [:label, {field, [@internal_one[@source.source]]}]]
      end

      test "relationship: #{source.source}" do
        field = @source.field

        assert {:ok, {[], [offers: [:id, ^field]], template}} =
                 process(:read, [%{"offers" => ["id", %{name(field) => @source.nested}]}])

        assert template == [offers: [:id, {field, @internal[@source.source]}]]
      end
    end
  end

  describe "generic action return" do
    for source <- SubfieldSources.all() do
      @source source
      test "generic return: #{source.source}" do
        internal = @internal[@source.source]

        assert {:ok, {[], [], ^internal}} = process(@source.quote, @source.nested)

        assert {:ok, {[], [], [one]}} = process(@source.quote_list, [@source.one])
        assert one == @internal_one[@source.source]

        field = @source.field

        assert {:ok, {[], [], template}} =
                 process(:quote_summary, [%{name(field) => [@source.one]}, "note"])

        assert template == [:note, {field, [@internal_one[@source.source]]}]
      end
    end
  end

  describe "client names" do
    test "explicit client names select their fields" do
      assert {:ok, {_select, [], template}} =
               process(:read, [
                 %{"palette" => ["accentColor"]},
                 %{"coords" => ["accuracyMeters", "recordedAt"]}
               ])

      assert template == [palette: [:accent], coords: [:accuracy, :recorded_at]]
    end

    # Only client names select a sub-field, as in 0.20, so a request that works
    # on 0.19.4 works on 0.20 too.
    test "the raw name of a field with an explicit client name is unknown" do
      assert {:error, {:unknown_field, "accent", "field_constrained_type", _path}} =
               process(:read, [%{"palette" => ["accent"]}])
    end
  end

  describe "bare selection" do
    test "bare stays bare" do
      assert {:ok, {[:palette], [], [:palette]}} = process(:read, ["palette"])
      assert {:ok, {[], [], []}} = process(:quote_palette, [])
    end
  end

  describe "errors" do
    # As in 0.20, a type a declared field of which has an explicit client name
    # fails as a typed struct does, any other as a typed map.
    test "unknown sub-field" do
      assert process(:read, [%{"price" => ["nope"]}]) ==
               {:error, {:unknown_field, "nope", "map", [:price]}}

      assert process(:read, [%{"palette" => ["nope"]}]) ==
               {:error, {:unknown_field, "nope", "field_constrained_type", [:palette]}}

      assert process(:read, [%{"coords" => ["nope"]}]) ==
               {:error, {:unknown_field, "nope", "field_constrained_type", [:coords]}}

      assert process(:quote_point, ["z"]) == {:error, {:unknown_field, "z", "map", []}}
    end

    test "undeclared sub-key is unknown" do
      assert process(:read, [%{"coords" => ["internal"]}]) ==
               {:error, {:unknown_field, "internal", "field_constrained_type", [:coords]}}
    end

    test "typescript_fields/0 without client names fails as a typed map" do
      for type <- [Types.NoNames, Types.EmptyNames, Types.OtherNames] do
        assert select_unknown(type) == {:unknown_field, "nope", "map", []}
      end
    end

    test "a typescript_fields/0 spec's client_name fails as a typed struct" do
      assert select_unknown(Types.SpecClientName) ==
               {:unknown_field, "nope", "field_constrained_type", []}
    end

    test "composite_types/1 named by typescript_field_names/0 fails as a typed struct" do
      assert select_unknown(Types.NamedComposite) ==
               {:unknown_field, "nope", "field_constrained_type", []}
    end

    test "duplicate sub-fields" do
      assert process(:read, [%{"price" => ["amount", "amount"]}]) ==
               {:error, {:duplicate_field, :amount, [:price]}}
    end

    test "sub-fields take no arguments" do
      assert {:error, {:invalid_field_format, _field, [:price]}} =
               process(:read, [%{"price" => [%{"amount" => %{"args" => %{}}}]}])
    end

    test "a scalar sub-field takes no nested selection" do
      assert {:error,
              {:invalid_field_selection, :primitive_type, _type, ["x"], [:price, :amount]}} =
               process(:read, [%{"price" => [%{"amount" => ["x"]}]}])
    end

    test "a named sub-field type outside the type lookup takes no nested selection" do
      type = TypeResolver.resolve(Types.WithEnum, [])
      ctx = AshTypescript.manifest_module()

      assert %{kind: :type_ref} = TypeResolver.resolve(Types.Stage, [])

      assert FieldSelector.select_custom_type_fields(type, [%{"status" => []}], [], ctx) ==
               {[], [], [:status]}

      assert {:invalid_field_selection, :primitive_type, %{kind: :type_ref}, ["x"], [:status]} =
               catch_throw(
                 FieldSelector.select_custom_type_fields(type, [%{"status" => ["x"]}], [], ctx)
               )
    end

    test "an array sub-field takes no nested selection" do
      type = TypeResolver.resolve(Types.WithEnum, [])
      ctx = AshTypescript.manifest_module()

      assert FieldSelector.select_custom_type_fields(type, [%{"tags" => []}], [], ctx) ==
               {[], [], [:tags]}

      assert {:invalid_field_selection, :primitive_type, %{kind: :string}, ["x"], [:tags]} =
               catch_throw(
                 FieldSelector.select_custom_type_fields(type, [%{"tags" => ["x"]}], [], ctx)
               )
    end

    test "a non-list selection keeps the primitive error" do
      assert {:error,
              {:invalid_field_selection, :primitive_type, _type, "amount", [:details, :price]}} =
               process(:read, [%{"details" => [%{"price" => "amount"}]}])
    end

    test "select_custom_type_fields/4 requires a selection" do
      type = Ash.Info.Manifest.Generator.TypeResolver.resolve(AshMoney.Types.Money, [])

      assert catch_throw(
               FieldSelector.select_custom_type_fields(
                 type,
                 [],
                 [],
                 AshTypescript.manifest_module()
               )
             ) ==
               {:requires_field_selection, :field_constrained_type, nil}
    end

    test "empty sub-field list" do
      assert process(:read, [%{"palette" => []}]) ==
               {:error, {:requires_field_selection, :attribute, :palette, []}}

      assert process(:read, [%{"display_palette" => []}]) ==
               {:error, {:requires_field_selection, :calculation, :display_palette, []}}

      assert process(:read, [%{"details" => [%{"point" => []}]}]) ==
               {:error, {:requires_field_selection, :field_constrained_type, :point, [:details]}}

      assert process(:read, [%{"summary" => [%{"coords" => []}]}]) ==
               {:error, {:requires_field_selection, :field_constrained_type, :coords, [:summary]}}

      assert process(:read, [%{"choice" => [%{"money" => []}]}]) ==
               {:error, {:requires_field_selection, :complex_type, :money, [:choice]}}

      assert process(:quote_summary, [%{"price" => []}]) ==
               {:error, {:requires_field_selection, :field_constrained_type, :price, []}}
    end

    test "undeclared map-like types still reject nesting" do
      assert process_on(Todo, :read, [%{"colorPalette" => ["primary"]}]) ==
               {:error, {:field_does_not_support_nesting, :color_palette, []}}
    end

    test "other primitives still reject nesting" do
      assert process(:read, [%{"name" => ["x"]}]) ==
               {:error, {:field_does_not_support_nesting, :name, []}}
    end

    test "load restrictions still apply" do
      restrictions = LoadRestrictions.normalize({:deny, [:display_palette]})

      assert {:error, {:load_denied, _paths} = denied} =
               process(:read, ["display_palette"], load_restrictions: restrictions)

      assert process(:read, [%{"display_palette" => ["primary"]}],
               load_restrictions: restrictions
             ) == {:error, denied}
    end

    test "load restrictions apply to calculations with arguments" do
      args = %{"pick" => "first"}
      selected = %{"pick_palette" => %{"args" => args, "fields" => ["primary"]}}
      bare = %{"pick_palette" => %{"args" => args}}

      deny = LoadRestrictions.normalize({:deny, [:pick_palette]})

      for fields <- [[selected], [bare]] do
        assert {:error, {:load_denied, ["pick_palette"]}} =
                 process(:read, fields, load_restrictions: deny)
      end

      allow = LoadRestrictions.normalize({:allow, [:display_palette]})

      assert {:error, {:load_not_allowed, ["pick_palette"]}} =
               process(:read, [selected], load_restrictions: allow)

      allow = LoadRestrictions.normalize({:allow, [:pick_palette]})

      assert {:ok, {[], [{:pick_palette, %{"pick" => "first"}}], [{:pick_palette, [:primary]}]}} =
               process(:read, [selected], load_restrictions: allow)
    end
  end
end
