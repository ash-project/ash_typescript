# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Codegen.NamedCustomTypesTest do
  # Declared custom types get an exported alias in the types file (plus an
  # `Input` alias when the input rendering differs), referenced at input
  # positions. Plain positions (filter values, metadata, identity and getBy
  # values) carry no field-selection markers and reference the aliases too.
  # Schema positions (resource schemas, field selection, generic action
  # results) reference a third alias, `<Name>TypedMapSchema`, which carries the
  # markers; a partial selection of the fields stays inline.
  use ExUnit.Case, async: false

  import AshTypescript.Test.CodegenTestHelper, only: [rpc_content: 1, types_content: 1]

  alias AshTypescript.Rpc.Codegen.Helpers.ConfigBuilder
  alias AshTypescript.Test.Task

  @theme_plain ~s({color: `#${string}`, accent: `#${string}` | null, score: CustomTypes.PriorityScore | null, code: ExternalCode, codes: Array<ExternalCode> | null})
  @theme_input ~s({color: `#${string}`, accent?: `#${string}` | null | undefined, score?: CustomTypes.PriorityScore | null | undefined, code: ExternalCode, codes?: Array<ExternalCode> | null | undefined})

  setup_all do
    {:ok, files} = AshTypescript.Test.CodegenTestHelper.generate_files()
    %{types: types_content(files), rpc: rpc_content(files)}
  end

  defp lines(content), do: String.split(content, "\n")

  defp line_starting(content, prefix),
    do: content |> lines() |> Enum.find(&String.starts_with?(&1, prefix))

  defp index!(content, text) do
    case :binary.match(content, text) do
      {index, _} -> index
      :nomatch -> flunk("#{inspect(text)} not found")
    end
  end

  describe "aliases" do
    test "each declared custom type gets an alias", %{types: types} do
      expected = [
        "export type Money = {currency: string, amount: Decimal};",
        "export type GeoPoint = {lat: number, lng: number};",
        "export type ColorPalette = {primary: string, secondary: string, accent: string};",
        "export type Theme = #{@theme_plain};",
        "export type LineItem = {label: string, price: Money, meta: {createdBy: string, id: UUID, isPublic: boolean, notes: string | null, priorityLevel: number | null} | null};"
      ]

      for line <- expected, do: assert(line in lines(types), "missing line: #{line}")
    end

    test "an Input alias only where the input rendering differs", %{types: types} do
      assert "export type ThemeInput = #{@theme_input};" in lines(types)

      assert "export type LineItemInput = {label: string, price: Money, meta?: TaskMetadataInputSchema | null | undefined};" in lines(
               types
             )

      refute types =~ "MoneyInput"
      refute types =~ "GeoPointInput"
      refute types =~ "ColorPaletteInput"
    end

    test "a type reaching a non-embedded resource gets only its plain alias", %{types: types} do
      [todo_ref] =
        Enum.filter(
          lines(types),
          &String.starts_with?(&1, "export type AshTypescriptTestTodoRef = ")
        )

      # A resource at a plain position is its attributes, not its selection schema
      assert todo_ref =~ "export type AshTypescriptTestTodoRef = {todo: {"
      assert todo_ref =~ "title: string"
      refute todo_ref =~ "ResourceSchema"

      refute types =~ "TodoRefInput"
      refute types =~ "{todo?: TodoInputSchema"
    end

    test "a NewType over :map gets no alias", %{types: types} do
      refute types =~ "export type ThemeMap"
    end

    test "declared definitions are roots for the primitive aliases" do
      # No resources: Decimal is declared because Money's alias uses it.
      aliases = AshTypescript.Codegen.TypeAliases.generate_ash_type_aliases([], %{}, [])

      assert "export type Decimal = string;" in lines(aliases)
      assert "export type Money = {currency: string, amount: Decimal};" in lines(aliases)
    end

    test "aliases are sorted and follow the primitive aliases", %{types: types} do
      indexes =
        Enum.map(
          [
            "export type Decimal",
            "// Declared custom types",
            "export type ColorPalette",
            "export type GeoPoint",
            "export type LineItem",
            "export type Money",
            "export type Theme"
          ],
          &index!(types, &1)
        )

      assert indexes == Enum.sort(indexes)
    end
  end

  describe "input references" do
    test "Task inputs reference the aliases; a NewType over :map stays inline", %{rpc: rpc} do
      refute rpc =~ "price?: {currency"
      refute rpc =~ "geoPoint?: {lat"
      assert rpc =~ "  geoPoint?: GeoPoint | null | undefined;"
      refute rpc =~ "theme?: {color"
      assert rpc =~ "  themeMap?: #{@theme_input} | null | undefined;"
    end

    test "RPC input types reference the aliases", %{rpc: rpc} do
      create_task = rpc |> String.split("export type CreateTaskInput = {") |> Enum.at(1)
      create_task = create_task |> String.split("};") |> hd()

      assert create_task =~ "  price?: Money | null | undefined;"
      assert create_task =~ "  theme?: ThemeInput | null | undefined;"

      create_todo = rpc |> String.split("export type CreateTodoInput = {") |> Enum.at(1)
      create_todo = create_todo |> String.split("};") |> hd()

      assert create_todo =~ "  colorPalette?: ColorPalette | null | undefined;"

      assert rpc =~ "export type EchoLineItemInput = {\n  lineItem: LineItemInput;\n};"
    end

    test "a calculation argument references the input alias", %{types: types} do
      assert types =~
               ~s(  themeLabel: { __type: "ComplexCalculation"; __returnType: string | null; __args: { theme: ThemeInput }; };)
    end

    test "a union input member references the input alias", %{rpc: rpc} do
      assert rpc =~
               "export type DescribeStyleInput = {\n  style: { theme: ThemeInput } | { label: string };\n};"
    end

    test "the RPC file imports the aliases it uses", %{rpc: rpc} do
      import_line = line_starting(rpc, "import type {") |> String.trim_trailing()
      assert import_line =~ ~s(} from "./ash_types";)

      names =
        import_line
        |> String.replace(~r/^import type \{ | \} from .*$/, "")
        |> String.split(", ")

      for name <- ~w(ColorPalette GeoPoint LineItemInput Money ThemeInput) do
        assert name in names, "#{name} not imported"
      end
    end
  end

  describe "plain positions" do
    test "filter values reference the input alias", %{types: types} do
      price = filter_block(types, "TaskFilterInput", "price")
      assert price =~ "    eq?: Money;\n"
      assert price =~ "    notEq?: Money;\n"
      assert price =~ "    in?: Array<Money>;\n"

      assert filter_block(types, "TaskFilterInput", "geoPoint") =~ "    eq?: GeoPoint;\n"
      assert filter_block(types, "TaskFilterInput", "theme") =~ "    eq?: ThemeInput;\n"
      assert filter_block(types, "TodoFilterInput", "colorPalette") =~ "    eq?: ColorPalette;\n"
    end

    test "filter values of other typed maps take their input shape", %{types: types} do
      assert types =~
               "    eq?: {totalCount1: number, isComplete?: boolean | null | undefined, lastUpdatedAt?: UtcDateTime | null | undefined};\n"

      refute types =~ ~r/^    eq\?: \{totalCount1.*__type/m
    end

    test "union filter values are { member: input } objects, records left out", %{
      types: types
    } do
      content = filter_block(types, "InputParsingResourceFilterInput", "content")

      assert content =~
               ~s(    eq?: { data: {itemCount: number, isCached?: boolean | null | undefined} } | { simpleValue: string };)

      refute content =~ "text:"

      refute content =~ "__type"
    end

    test "metadata values are plain", %{rpc: rpc} do
      assert rpc =~
               """
               export type ReadTasksWithTypedMapMetadataMetadata = {
                 auditEntries: Array<{fieldName: string | null, oldValue: string | null}> | null;
                 completionInfo: {completedAt: string | null, completedBy: string | null} | null;
                 total: Money | null;
               };
               """
    end

    test "identity values use the input mapping" do
      assert ConfigBuilder.build_identity_config_field(
               Task,
               [:_primary_key],
               [],
               lookup_with_id_typed_as(:price)
             ) == ["  identity: Money;"]

      assert ConfigBuilder.build_identity_config_field(
               Task,
               [:_primary_key],
               [],
               lookup_with_id_typed_as(:theme)
             ) == ["  identity: ThemeInput;"]
    end

    test "getBy values use the input mapping" do
      # get_user_by_email's wire entrypoint has get_by: [:email]; type it as Task's theme.
      lookup = AshTypescript.resource_lookup()
      theme_type = Map.fetch!(Map.fetch!(lookup, Task).fields, :theme).type
      user = Map.fetch!(lookup, AshTypescript.Test.User)
      fields = Map.update!(user.fields, :email, &%{&1 | type: theme_type})
      lookup = Map.put(lookup, AshTypescript.Test.User, %{user | fields: fields})

      assert ConfigBuilder.build_get_by_config_field(
               AshTypescript.Test.User,
               %{name: :get_user_by_email},
               lookup
             ) == ["  getBy: {", "    email: ThemeInput;", "  };"]
    end
  end

  # The `field` block of the `filter_type` filter input type.
  defp filter_block(types, filter_type, field) do
    [_, after_type] = String.split(types, "export type #{filter_type} = {\n", parts: 2)
    [_, block] = String.split(after_type, "\n  #{field}?: {\n", parts: 2)
    block |> String.split("\n  };", parts: 2) |> hd() |> Kernel.<>("\n")
  end

  # The resource lookup, with Task's `id` typed as the `source` field's type.
  defp lookup_with_id_typed_as(source) do
    lookup = AshTypescript.resource_lookup()
    task = Map.fetch!(lookup, Task)
    source_type = Map.fetch!(task.fields, source).type
    fields = Map.update!(task.fields, :id, &%{&1 | type: source_type})
    Map.put(lookup, Task, %{task | fields: fields})
  end

  @money_schema ~s({currency: string, amount: Decimal, __type: "TypedMap", __primitiveFields: "currency" | "amount"})

  describe "schema aliases" do
    test "each aliased type gets a schema alias with the field-selection markers", %{
      types: types
    } do
      expected = [
        "export type MoneyTypedMapSchema = #{@money_schema};",
        ~s(export type GeoPointTypedMapSchema = {lat: number, lng: number, __type: "TypedMap", __primitiveFields: "lat" | "lng"};),
        ~s(export type ThemeTypedMapSchema = {color: `#${string}`, accent: `#${string}` | null, score: CustomTypes.PriorityScore | null, code: ExternalCode, codes: Array<ExternalCode> | null, __type: "TypedMap", __primitiveFields: "color" | "accent" | "score" | "code" | "codes"};)
      ]

      for line <- expected, do: assert(line in lines(types), "missing line: #{line}")
    end

    test "a nested aliased type references its own schema alias", %{types: types} do
      assert ~s(export type LineItemTypedMapSchema = {label: string, price: MoneyTypedMapSchema, meta: { __type: "Relationship"; __resource: TaskMetadataResourceSchema | null; }, __type: "TypedMap", __primitiveFields: "label"};) in lines(
               types
             )
    end

    test "a type reaching a non-embedded resource gets no schema alias", %{types: types} do
      refute types =~ "AshTypescriptTestTodoRefTypedMapSchema"
    end

    test "a NewType over :map gets no schema alias", %{types: types} do
      refute types =~ "ThemeMapTypedMapSchema"
    end

    test "each schema alias follows its plain and input aliases", %{types: types} do
      indexes =
        Enum.map(
          [
            "export type Money = ",
            "export type MoneyTypedMapSchema = ",
            "export type Theme = ",
            "export type ThemeInput = ",
            "export type ThemeTypedMapSchema = "
          ],
          &index!(types, &1)
        )

      assert indexes == Enum.sort(indexes)
    end

    test "codegen without resource schemas emits none" do
      aliases = AshTypescript.Codegen.TypeAliases.generate_aliases_for_roots([], [money()])

      assert "export type Money = {currency: string, amount: Decimal};" in lines(aliases)
      refute aliases =~ "MoneyTypedMapSchema"
    end
  end

  describe "schema positions reference the schema alias" do
    test "resource schema fields", %{types: types} do
      task = schema_block(types, "TaskResourceSchema")

      assert task =~ "  price: MoneyTypedMapSchema | null;\n"
      assert task =~ "  geoPoint: GeoPointTypedMapSchema | null;\n"
      assert task =~ "  theme: ThemeTypedMapSchema | null;\n"
      refute task =~ "currency: string"

      assert schema_block(types, "TaskAttributesOnlySchema") =~
               "  price: MoneyTypedMapSchema | null;\n"
    end

    test "array fields keep the __array marker", %{types: types} do
      assert schema_block(types, "TaskResourceSchema") =~
               "  prices: MoneyTypedMapSchema & { __array: true } | null;\n"
    end

    test "union members", %{types: types} do
      assert schema_block(types, "TaskResourceSchema") =~
               ~s(  priceOrLabel: { __type: "Union"; __primitiveFields: "label"; money?: MoneyTypedMapSchema; label?: string; } | null;\n)
    end

    test "a generic action's result and field selection", %{rpc: rpc} do
      assert line_starting(rpc, "export type EchoLineItemFields = ") ==
               "export type EchoLineItemFields = UnifiedFieldSelection<LineItemTypedMapSchema>[];"

      assert rpc =~ "> = InferResult<LineItemTypedMapSchema, Fields>;"

      assert line_starting(rpc, "export type EchoPricesFields = ") ==
               "export type EchoPricesFields = UnifiedFieldSelection<MoneyTypedMapSchema>[];"

      assert rpc =~ "> = Array<InferResult<MoneyTypedMapSchema, Fields>>;"
    end

    test "a type reaching a non-embedded resource stays inline", %{rpc: rpc} do
      assert line_starting(rpc, "export type GetTodoRefFields = ") =~
               ~s(UnifiedFieldSelection<{todo: { __type: "Relationship"; __resource: TodoResourceSchema)
    end

    test "the RPC file imports the schema aliases it uses", %{rpc: rpc} do
      import_line = line_starting(rpc, "import type {")
      assert import_line =~ ~r/\bLineItemTypedMapSchema\b/
      assert import_line =~ ~r/\bMoneyTypedMapSchema\b/
    end

    test "a partial selection stays inline" do
      assert AshTypescript.Codegen.TypeMapper.build_map_type(money(), ["currency"]) ==
               ~s({currency: string, __type: "TypedMap", __primitiveFields: "currency"})
    end
  end

  defp money do
    Enum.find(
      AshTypescript.manifest().types,
      &(&1.module == AshMoney.Types.Money)
    )
  end

  # The body of the `name` object type, up to its closing brace.
  defp schema_block(types, name) do
    [_, after_type] = String.split(types, "export type #{name} = {\n", parts: 2)
    after_type |> String.split("\n};", parts: 2) |> hd() |> Kernel.<>("\n")
  end
end
