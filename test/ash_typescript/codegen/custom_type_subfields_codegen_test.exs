# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Codegen.CustomTypeSubfieldsCodegenTest do
  @moduledoc """
  The generated TypeScript for sub-field selection of custom types with
  declared fields (`AshTypescript.TypeSystem.CustomTypeFields`): the utility
  types, the `__customTypeFields` marker on schemas and literals, restricted
  schemas, generic actions and typed queries.
  """
  use ExUnit.Case, async: false

  alias Ash.Info.Manifest.Generator.TypeResolver
  alias AshTypescript.Codegen.TypeMapper
  alias AshTypescript.Rpc.Codegen.FunctionGenerators.TypedQueries
  alias AshTypescript.Rpc.Codegen.TypeGenerators.RestrictedSchema
  alias AshTypescript.Test.CodegenTestHelper

  @money "{ currency: string; amount: Decimal }"
  @palette "{ primary: string; accentColor: string | null }"
  @coords "{ lat: number; lng: number; recordedOn: AshDate | null; " <>
            "recordedAt: UtcDateTimeUsec | null; source: string | null; " <>
            "accuracyMeters: Decimal | null }"
  @point "{ x: number; y: number }"
  @brand_palette "{ primary: string; highlight: string | null }"

  # The sub-field object of each declared field of SubfieldItem, by client name.
  @item_markers %{
    "price" => @money,
    "prices" => @money,
    "displayPrice" => @money,
    "firstOfferPrice" => @money,
    "offerPrices" => @money,
    "palette" => @palette,
    "palettes" => @palette,
    "displayPalette" => @palette,
    "firstOfferPalette" => @palette,
    "offerPalettes" => @palette,
    "coords" => @coords,
    "coordsList" => @coords,
    "displayCoords" => @coords,
    "firstOfferCoords" => @coords,
    "offerCoordsList" => @coords,
    "point" => @point,
    "points" => @point,
    "displayPoint" => @point,
    "firstOfferPoint" => @point,
    "offerPoints" => @point,
    "positivePrice" => @money,
    "positivePrices" => @money,
    "displayPositivePrice" => @money,
    "firstOfferPositivePrice" => @money,
    "offerPositivePrices" => @money,
    "brandPalette" => @brand_palette,
    "brandPalettes" => @brand_palette,
    "displayBrandPalette" => @brand_palette,
    "firstOfferBrandPalette" => @brand_palette,
    "offerBrandPalettes" => @brand_palette,
    "preciseCoords" => @coords,
    "preciseCoordsList" => @coords,
    "displayPreciseCoords" => @coords,
    "firstOfferPreciseCoords" => @coords,
    "offerPreciseCoordsList" => @coords,
    "gridPoint" => @point,
    "gridPoints" => @point,
    "displayGridPoint" => @point,
    "firstOfferGridPoint" => @point,
    "offerGridPoints" => @point
  }

  setup_all do
    {:ok, generated} = CodegenTestHelper.generate_all_content()
    %{generated: generated}
  end

  # The body of `export type <name> = { ... };`.
  defp schema_block(generated, name) do
    [_, rest] = String.split(generated, "export type #{name} = {\n", parts: 2)
    [block, _] = String.split(rest, "\n};", parts: 2)
    block
  end

  defp marker_line(block) do
    block |> String.split("\n") |> Enum.find(&String.starts_with?(&1, "  __customTypeFields: "))
  end

  # The marker of the four sources' fields, then their NewTypes', in that
  # order.
  defp four_sources(separator),
    do:
      "price: #{@money}#{separator}palette: #{@palette}#{separator}" <>
        "coords: #{@coords}#{separator}point: #{@point}#{separator}" <>
        "positivePrice: #{@money}#{separator}brandPalette: #{@brand_palette}#{separator}" <>
        "preciseCoords: #{@coords}#{separator}gridPoint: #{@point}"

  describe "utility types" do
    test "utility types declare the sub-field selection types", %{generated: generated} do
      for declaration <- [
            "export type CustomTypeFieldMap<T>",
            "export type CustomTypeFieldKeys<T>",
            "export type CustomTypeSubfield<",
            "export type CustomTypeFieldSelection<T>",
            "export type InferCustomTypeValue<",
            "export type InferCustomTypeResult<",
            "export type InferTypedMapEntry<"
          ] do
        assert generated =~ declaration
      end
    end

    test "complex field keys exclude the marker", %{generated: generated} do
      omitted = ~s("__primitiveFields" | "__type" | "__customTypeFields" | T["__primitiveFields"])

      assert generated |> String.split(omitted) |> length() == 3
    end
  end

  describe "__customTypeFields on schemas" do
    test "resource schema marks declared fields", %{generated: generated} do
      block = schema_block(generated, "SubfieldItemResourceSchema")

      # In the order of the schema's primitive fields.
      [_, primitives] = Regex.run(~r/__primitiveFields: (.*);/, block)

      keys =
        ~r/"(\w+)"/
        |> Regex.scan(primitives, capture: :all_but_first)
        |> List.flatten()
        |> Enum.filter(&Map.has_key?(@item_markers, &1))

      assert length(keys) == 40

      expected = Enum.map_join(keys, "; ", &"#{&1}: #{@item_markers[&1]}")
      assert marker_line(block) == "  __customTypeFields: { #{expected} };"

      assert block =~ "  palette: CustomTypes.Palette | null;\n"
      assert block =~ "  price: Money | null;\n"
    end

    test "attributes-only schema marks declared attributes", %{generated: generated} do
      block = schema_block(generated, "SubfieldItemAttributesOnlySchema")

      assert marker_line(block) ==
               "  __customTypeFields: { brandPalette: #{@brand_palette}; " <>
                 "brandPalettes: #{@brand_palette}; coords: #{@coords}; " <>
                 "coordsList: #{@coords}; gridPoint: #{@point}; gridPoints: #{@point}; " <>
                 "palette: #{@palette}; palettes: #{@palette}; point: #{@point}; " <>
                 "points: #{@point}; positivePrice: #{@money}; positivePrices: #{@money}; " <>
                 "preciseCoords: #{@coords}; preciseCoordsList: #{@coords}; " <>
                 "price: #{@money}; prices: #{@money} };"
    end

    test "Task gets the marker", %{generated: generated} do
      for name <- ["TaskResourceSchema", "TaskAttributesOnlySchema"] do
        assert marker_line(schema_block(generated, name)) ==
                 "  __customTypeFields: { price: #{@money} };"
      end
    end

    test "undeclared map-like types get no marker", %{generated: generated} do
      block = schema_block(generated, "TodoResourceSchema")

      assert block =~ "colorPalette"
      refute block =~ "__customTypeFields"
    end

    test "offer and embedded schemas are marked", %{generated: generated} do
      for name <- ["SubfieldOfferResourceSchema", "SubfieldTagResourceSchema"] do
        assert marker_line(schema_block(generated, name)) ==
                 "  __customTypeFields: { brandPalette: #{@brand_palette}; " <>
                   "coords: #{@coords}; gridPoint: #{@point}; palette: #{@palette}; " <>
                   "point: #{@point}; positivePrice: #{@money}; preciseCoords: #{@coords}; " <>
                   "price: #{@money} };"
      end
    end

    test "typed map, typed struct and union literals are marked", %{generated: generated} do
      block = schema_block(generated, "SubfieldItemResourceSchema")

      typed_map_marker = ", __customTypeFields: { #{four_sources("; ")} }}"

      keys =
        ~s("price" | "palette" | "coords" | "point" | ) <>
          ~s("positivePrice" | "brandPalette" | "preciseCoords" | "gridPoint")

      assert block =~
               ~s(  details: {price: Money | null, palette: CustomTypes.Palette | null, ) <>
                 ~s(coords: CustomTypes.Coordinates | null, point: CustomTypes.CompositePoint | null, ) <>
                 ~s(positivePrice: CustomTypes.PositiveMoney | null, ) <>
                 ~s(brandPalette: CustomTypes.Palette | null, ) <>
                 ~s(preciseCoords: CustomTypes.Coordinates | null, ) <>
                 ~s(gridPoint: CustomTypes.CompositePoint | null, ) <>
                 ~s(note: string | null, __type: "TypedMap", ) <>
                 ~s(__primitiveFields: #{keys} | "note") <>
                 typed_map_marker <> " | null;"

      assert block =~
               ~s(__primitiveFields: #{keys} | "label") <> typed_map_marker <> " | null;"

      assert block =~
               ~s(  choice: { __type: "Union"; ) <>
                 ~s(__primitiveFields: "money" | "palette" | "coords" | "point" | ) <>
                 ~s("positiveMoney" | "brandPalette" | "preciseCoords" | "gridPoint" | "label"; ) <>
                 "__customTypeFields: { money: #{@money}; palette: #{@palette}; " <>
                 "coords: #{@coords}; point: #{@point}; positiveMoney: #{@money}; " <>
                 "brandPalette: #{@brand_palette}; preciseCoords: #{@coords}; " <>
                 "gridPoint: #{@point} }; money?: Money;"
    end

    test "filter types are unchanged: no marker", %{generated: generated} do
      block = schema_block(generated, "SubfieldItemFilterInput")

      assert block =~ ~s(eq?: { __type: "Union"; __primitiveFields: "money" | "palette")
      assert block =~ ~s(eq?: {price: Money | null, palette: CustomTypes.Palette | null)
      refute block =~ "__customTypeFields"
    end

    test "route results and channel payloads get no marker" do
      union = [types: [money: [type: AshMoney.Types.Money], label: [type: :string]]]

      expected =
        ~s({ __type: "Union"; __primitiveFields: "money" | "label"; money?: Money; label?: string; })

      assert TypeMapper.map_route_result_type(:union, union) == expected
      assert TypeMapper.map_channel_payload_type(:union, union) == expected

      assert TypeMapper.map_channel_payload_type(Ash.Type.Map,
               fields: [choice: [type: :union, constraints: union]]
             ) ==
               "{choice: #{expected} | null}"

      assert TypeMapper.map_type(:union, union, :output) =~ "__customTypeFields: { money: "
    end

    test "sub-field names follow the output formatter" do
      AshTypescript.Test.TestHelpers.restore_application_env_on_exit([:output_field_formatter])
      Application.put_env(:ash_typescript, :output_field_formatter, :pascal_case)
      {:ok, generated} = CodegenTestHelper.generate_all_content()
      block = schema_block(generated, "SubfieldItemResourceSchema")
      marker = marker_line(block)

      assert marker =~ "Price: { Currency: string; Amount: Decimal }"
      assert marker =~ "Palette: { Primary: string; accentColor: string | null }"
      # An explicit client name doesn't follow the formatter.
      assert marker =~ "; accuracyMeters: Decimal | null }"
    end
  end

  describe "restricted schemas" do
    test "denied calculation is removed from the marker", %{generated: generated} do
      assert generated =~
               """
               type ListSubfieldItemsDeniedSchema = Omit<SubfieldItemResourceSchema, '__primitiveFields' | '__customTypeFields' | 'displayPalette'> & {
                 __primitiveFields: Exclude<SubfieldItemResourceSchema["__primitiveFields"], 'displayPalette'>;
                 __customTypeFields: Omit<SubfieldItemResourceSchema["__customTypeFields"], 'displayPalette'>;
               };
               """
    end

    test "a calculation with arguments of a declared type adds no marker to rewrite" do
      # Such a calculation is a complex field, so the resource schema has no
      # __customTypeFields marker for the restricted schema to rewrite.
      calculation = %Ash.Info.Manifest.Field{
        name: :palette_for,
        kind: :calculation,
        type: TypeResolver.resolve(AshTypescript.Test.Palette, []),
        allow_nil?: true,
        arguments: [
          %Ash.Info.Manifest.Argument{name: :shade, type: TypeResolver.resolve(:string, [])}
        ]
      }

      lookup =
        Map.update!(AshTypescript.resource_lookup(), AshTypescript.Test.Todo, fn resource ->
          %{resource | fields: Map.put(resource.fields, :palette_for, calculation)}
        end)

      {schema, "ListTodosDenyUserSchema"} =
        RestrictedSchema.get_schema_and_reference(
          AshTypescript.Test.Todo,
          %{denied_loads: [:user]},
          "ListTodosDenyUser",
          lookup
        )

      refute schema =~ "__customTypeFields"
    end

    test "restricted schemas without declared types are unchanged", %{generated: generated} do
      assert generated =~
               """
               type ListTodosDenyUserSchema = Omit<TodoResourceSchema, '__primitiveFields' | 'user'> & {
                 __primitiveFields: Exclude<TodoResourceSchema["__primitiveFields"], 'user'>;
               };
               """
    end
  end

  describe "calculations with arguments returning a declared type" do
    test "each is a complex calculation with its sub-fields", %{generated: generated} do
      block = schema_block(generated, "SubfieldItemResourceSchema")

      for {name, return_type, sub_fields} <- [
            {"pickPrice", "Money", @money},
            {"pickPalette", "CustomTypes.Palette", @palette},
            {"pickCoords", "CustomTypes.Coordinates", @coords},
            {"pickPoint", "CustomTypes.CompositePoint", @point},
            {"pickPositivePrice", "CustomTypes.PositiveMoney", @money},
            {"pickBrandPalette", "CustomTypes.Palette", @brand_palette},
            {"pickPreciseCoords", "CustomTypes.Coordinates", @coords},
            {"pickGridPoint", "CustomTypes.CompositePoint", @point}
          ] do
        assert block =~
                 ~s(  #{name}: { __type: "ComplexCalculation"; __returnType: #{return_type} | null; ) <>
                   ~s(__args: { pick: string }; __subFields: #{sub_fields}; };)
      end

      assert block =~
               ~s(  pickPalettes: { __type: "ComplexCalculation"; ) <>
                 ~s(__returnType: Array<CustomTypes.Palette> | null; ) <>
                 ~s(__args: { pick: string }; __subFields: #{@palette}; };)

      refute marker_line(block) =~ "pick"
    end

    test "other calculations with arguments are unchanged", %{generated: generated} do
      assert schema_block(generated, "OrgTodoResourceSchema") =~
               ~s(  self: { __type: "ComplexCalculation"; __returnType: OrgTodoResourceSchema | null; ) <>
                 ~s(__args: { prefix?: string | null }; };)
    end

    test "the selection and the result take the sub-fields", %{generated: generated} do
      assert generated =~ "? { args: Args; fields?: ReadonlyArray<keyof SubFields & string> }"

      assert generated =~ "InferCustomTypeResult<ReturnType, SubFields, CalcFields>"
    end
  end

  describe "generic actions returning a declared type" do
    test "quotePalette takes optional fields", %{generated: generated} do
      assert generated =~ ~s(export type QuotePaletteFields = Array<"primary" | "accentColor">;)

      assert generated =~
               """
               export type InferQuotePaletteResult<
                 Fields extends Readonly<QuotePaletteFields> | undefined = undefined,
               > = InferCustomTypeResult<CustomTypes.Palette, #{@palette}, Fields>;
               """

      assert generated =~
               """
               export async function quotePalette<Fields extends Readonly<QuotePaletteFields> | undefined = undefined>(
                 config: {
                 tenant?: string;
                 hookCtx?: ActionHookContext;
                 fields?: Fields;
               """

      assert generated =~
               "): Promise<QuotePaletteResult<Fields extends undefined ? [] : Fields>> {"
    end

    test "quotePrices uses the array type", %{generated: generated} do
      assert generated =~ ~s(export type QuotePricesFields = Array<"currency" | "amount">;)
      assert generated =~ "InferCustomTypeResult<Array<Money>, #{@money}, Fields>;"
    end

    test "the function sends fields", %{generated: generated} do
      for name <- ["quotePoint", "quotePointChannel"] do
        [_, body] = String.split(generated, "export async function #{name}<", parts: 2)
        [body, _] = String.split(body, "\n}\n\n", parts: 2)

        assert body =~ ~s(action: "quote_point",)
        assert body =~ "...(config.fields !== undefined && { fields: config.fields })"
      end
    end

    test "other primitive generic actions are unchanged", %{generated: generated} do
      assert generated =~ "export type InferGetImportantDatesResult = Array<AshDate>;"
      refute generated =~ "GetImportantDatesFields"

      assert generated =~
               """
               export async function getImportantDates(
                 config: {
                 tenant?: string;
                 hookCtx?: ActionHookContext;
                 headers?: Record<string, string>;
               """
    end
  end

  describe "typed queries" do
    test "sub-field names are client names", %{generated: generated} do
      fields =
        ~s(["id", { price: ["currency", "amount"] }, { palette: ["accentColor"] }, ) <>
          ~s({ coords: ["lat", "recordedAt"] }, { point: ["x"] }, { brandPalette: ["highlight"] }, ) <>
          ~s({ pickPalette: { args: { pick: "second" }, fields: ["accentColor"] } }, ) <>
          ~s({ offers: [{ price: ["amount"] }] }])

      assert generated =~
               "export type SubfieldItemSelectionResult = " <>
                 "Array<InferResult<SubfieldItemResourceSchema, #{fields}>>;"

      assert generated =~
               "export const subfieldItemSelection = #{fields} satisfies ListSubfieldItemsFields;"
    end

    test "sub-field names are client names in every position" do
      typed_query = %AshTypescript.Rpc.TypedQuery{
        name: :palettes_everywhere,
        ts_result_type_name: "PalettesEverywhereResult",
        ts_fields_const_name: "palettesEverywhere",
        fields: [
          :id,
          %{palettes: [:accent]},
          %{display_palette: [:accent]},
          %{first_offer_palette: [:accent]},
          %{details: [%{palette: [:primary, :accent]}]},
          %{summary: [%{palette: [:accent]}]},
          %{choice: [%{palette: [:accent]}]},
          %{tag: [%{palette: [:accent]}]},
          %{offers: [:id, %{palette: [:accent]}]}
        ]
      }

      generated =
        TypedQueries.generate_typed_query_type_and_const(
          AshTypescript.Test.SubfieldItem,
          Ash.Resource.Info.action(AshTypescript.Test.SubfieldItem, :read),
          typed_query,
          [],
          []
        )

      assert generated =~
               "export const palettesEverywhere = " <>
                 ~s(["id", { palettes: ["accentColor"] }, { displayPalette: ["accentColor"] }, ) <>
                 ~s({ firstOfferPalette: ["accentColor"] }, ) <>
                 ~s({ details: [{ palette: ["primary", "accentColor"] }] }, ) <>
                 ~s({ summary: [{ palette: ["accentColor"] }] }, ) <>
                 ~s({ choice: [{ palette: ["accentColor"] }] }, ) <>
                 ~s({ tag: [{ palette: ["accentColor"] }] }, ) <>
                 ~s({ offers: ["id", { palette: ["accentColor"] }] }];)
    end

    test "a calculation with arguments takes client-named sub-fields" do
      typed_query = %AshTypescript.Rpc.TypedQuery{
        name: :picked_palette,
        ts_result_type_name: "PickedPaletteResult",
        ts_fields_const_name: "pickedPalette",
        fields: [
          :id,
          %{pick_palette: %{args: %{pick: "first"}, fields: [:accent]}},
          %{pick_price: %{args: %{pick: "first"}}}
        ]
      }

      generated =
        TypedQueries.generate_typed_query_type_and_const(
          AshTypescript.Test.SubfieldItem,
          Ash.Resource.Info.action(AshTypescript.Test.SubfieldItem, :read),
          typed_query,
          [],
          []
        )

      assert generated =~
               "export const pickedPalette = " <>
                 ~s(["id", { pickPalette: { args: { pick: "first" }, fields: ["accentColor"] } }, ) <>
                 ~s({ pickPrice: { args: { pick: "first" } } }];)
    end
  end
end
