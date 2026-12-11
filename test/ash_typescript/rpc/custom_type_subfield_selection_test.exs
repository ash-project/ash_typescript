# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.CustomTypeSubfieldSelectionTest.UntypedMeta do
  @moduledoc false
  # A NewType over an unconstrained map: untyped, like the map itself.
  use Ash.Type.NewType, subtype_of: :map
end

defmodule AshTypescript.Rpc.CustomTypeSubfieldSelectionTest.Untyped do
  @moduledoc false
  # A map-storage type whose declared fields include untyped ones (an
  # unconstrained map, a term, an array of maps and a NewType over a map),
  # which 0.20 sends as produced.
  use Ash.Type

  @impl true
  def storage_type(_), do: :map

  @impl true
  def cast_input(value, _), do: {:ok, value}

  @impl true
  def cast_stored(value, _), do: {:ok, value}

  @impl true
  def dump_to_native(value, _), do: {:ok, value}

  def typescript_type_name, do: "Record<string, any>"

  def typescript_fields do
    [
      meta: [type: :map],
      tag: [type: :term],
      metas: [type: {:array, :map}],
      item_count: [type: :decimal],
      extra: [type: AshTypescript.Rpc.CustomTypeSubfieldSelectionTest.UntypedMeta]
    ]
  end
end

defmodule AshTypescript.Rpc.CustomTypeSubfieldSelectionTest do
  @moduledoc """
  Sub-field selection of map-like custom types with declared fields, end to
  end: for every source of declared fields (`AshTypescript.Test.SubfieldSources`)
  in every position, a nested selection returns only the selected fields,
  formatted as 0.20 formats them (`expected_nested` / `expected_one`).
  Bare selection is pinned by `AshTypescript.Rpc.CustomTypeBareSelectionTest`.
  """
  use ExUnit.Case, async: false

  alias Ash.Info.Manifest.Generator.TypeResolver
  alias AshTypescript.Rpc
  alias AshTypescript.Rpc.CustomTypeSubfieldSelectionTest.Untyped
  alias AshTypescript.Rpc.{ResultProcessor, ValueFormatter}
  alias AshTypescript.Test.{SubfieldItem, SubfieldOffer, SubfieldSources, TestHelpers}
  alias AshTypescript.Test.ThirdParty.Coordinates

  # Private ETS tables belong to the test process, so the records are created
  # per test: one item per source, each holding every source's `value`, with
  # two offers (`value` and `value_2`).
  setup do
    for source <- SubfieldSources.all() do
      item = Ash.create!(SubfieldItem, item_input(source), authorize?: false)

      for value <- [:value, :value_2] do
        Ash.create!(
          SubfieldOffer,
          Map.put(field_values(value), :subfield_item_id, item.id),
          authorize?: false
        )
      end
    end

    %{conn: TestHelpers.build_rpc_conn()}
  end

  defp item_input(source) do
    values = field_values(:value)

    values
    |> Map.merge(array_values())
    |> Map.merge(%{
      name: "item-#{source.source}",
      details: Map.put(values, :note, "details"),
      summary: Map.put(values, :label, "summary"),
      tag: Map.put(values, :label, "tag"),
      choice: %Ash.Union{type: source.member, value: source.value}
    })
  end

  defp array_values do
    Map.new(SubfieldSources.all(), &{&1.array_field, SubfieldSources.values(&1.source)})
  end

  defp field_values(key) do
    Map.new(SubfieldSources.all(), &{&1.field, Map.fetch!(&1, key)})
  end

  defp client(name), do: AshTypescript.FieldFormatter.format_field_name(name, :camel_case)

  # Runs the request, checks that no `SelectedFields` struct is left in the
  # raw result, and returns it after a JSON round trip.
  defp run(conn, params) do
    raw = Rpc.run_action(:ash_typescript, conn, params)
    refute_selected_fields_struct(raw)
    raw |> Jason.encode!() |> Jason.decode!()
  end

  defp refute_selected_fields_struct(value) do
    cond do
      is_struct(value, AshTypescript.Rpc.SelectedFields) ->
        flunk("a SelectedFields struct is left in the result: #{inspect(value)}")

      is_struct(value) ->
        :ok

      is_map(value) ->
        Enum.each(value, fn {_key, v} -> refute_selected_fields_struct(v) end)

      is_list(value) ->
        Enum.each(value, &refute_selected_fields_struct/1)

      true ->
        :ok
    end
  end

  defp list_items(conn, fields) do
    result = run(conn, %{"action" => "list_subfield_items", "fields" => ["name" | fields]})
    assert %{"success" => true, "data" => data} = result
    data
  end

  defp first_error(conn, params) do
    assert %{"success" => false, "errors" => [error | _]} = run(conn, params)
    error
  end

  describe "attribute" do
    for source <- SubfieldSources.all() do
      @source source
      test "attribute, all sub-fields: #{source.source}", %{conn: conn} do
        field = client(@source.field)
        items = list_items(conn, [%{field => @source.nested}])

        assert length(items) == length(SubfieldSources.all())
        for item <- items, do: assert(item[field] == @source.expected_nested)
      end

      test "attribute, one sub-field: #{source.source}", %{conn: conn} do
        field = client(@source.field)

        for item <- list_items(conn, [%{field => [@source.one]}]) do
          assert item[field] == @source.expected_one
        end
      end

      # An empty selection under a scalar sub-field selects it, as 0.20's
      # typed map selector does (`select_primitive(_, [], _)`).
      test "attribute, one sub-field with an empty selection: #{source.source}", %{conn: conn} do
        field = client(@source.field)

        for fields <- [
              [%{field => [%{@source.one => []}]}],
              [%{"details" => [%{field => [%{@source.one => []}]}]}]
            ],
            item <- list_items(conn, fields) do
          assert (item["details"] || item)[field] == @source.expected_one
        end
      end

      test "nil value: #{source.source}", %{conn: conn} do
        Ash.create!(SubfieldItem, %{name: "empty"}, authorize?: false)
        field = client(@source.field)

        item = Enum.find(list_items(conn, [%{field => @source.nested}]), &(&1["name"] == "empty"))
        assert Map.fetch!(item, field) == nil
      end

      test "array: #{source.source}", %{conn: conn} do
        field = client(@source.array_field)

        for item <- list_items(conn, [%{field => @source.nested}]) do
          assert item[field] == [@source.expected_nested, @source.expected_nested_2]
        end
      end
    end
  end

  describe "calculation and aggregates" do
    for source <- SubfieldSources.all() do
      @source source
      test "calculation: #{source.source}", %{conn: conn} do
        field = client(@source.calculation)

        for item <- list_items(conn, [%{field => @source.nested}]) do
          assert item[field] == @source.expected_nested
        end
      end

      test "first aggregate: #{source.source}", %{conn: conn} do
        field = client(@source.first_aggregate)

        for item <- list_items(conn, [%{field => @source.nested}]) do
          assert item[field] in [@source.expected_nested, @source.expected_nested_2]
        end
      end

      test "list aggregate: #{source.source}", %{conn: conn} do
        field = client(@source.list_aggregate)

        for item <- list_items(conn, [%{field => [@source.one]}]) do
          assert Enum.sort(item[field]) ==
                   Enum.sort([@source.expected_one, @source.expected_one_2])
        end
      end
    end
  end

  describe "calculation with arguments" do
    for source <- SubfieldSources.all() do
      @source source
      test "calculation with arguments: #{source.source}", %{conn: conn} do
        field = client(@source.calculation_with_args)
        array_field = client(@source.array_calculation_with_args)

        selection = [
          %{field => %{"args" => %{"pick" => "second"}, "fields" => @source.nested}},
          %{array_field => %{"args" => %{"pick" => "first"}, "fields" => [@source.one]}}
        ]

        for item <- list_items(conn, selection) do
          assert item[field] == @source.expected_nested_2
          assert item[array_field] == [@source.expected_one, @source.expected_one_2]
        end
      end
    end

    test "selected and bare next to each other", %{conn: conn} do
      selection = [
        %{"pickPrice" => %{"args" => %{"pick" => "first"}, "fields" => ["amount"]}},
        %{"pickPalette" => %{"args" => %{"pick" => "first"}}}
      ]

      for item <- list_items(conn, selection) do
        assert item["pickPrice"] == %{"amount" => "10.50"}
        assert item["pickPalette"] == SubfieldSources.get(:palette).bare
      end
    end
  end

  describe "nested positions" do
    for source <- SubfieldSources.all() do
      @source source
      test "typed map: #{source.source}", %{conn: conn} do
        field = client(@source.field)

        for item <- list_items(conn, [%{"details" => [%{field => [@source.one]}, "note"]}]) do
          assert item["details"] == %{field => @source.expected_one, "note" => "details"}
        end
      end

      test "typed struct: #{source.source}", %{conn: conn} do
        field = client(@source.field)

        for item <- list_items(conn, [%{"summary" => [%{field => @source.nested}]}]) do
          assert item["summary"] == %{field => @source.expected_nested}
        end
      end

      test "union member: #{source.source}", %{conn: conn} do
        member = client(@source.member)
        items = list_items(conn, [%{"choice" => [%{member => @source.nested}]}])
        item = Enum.find(items, &(&1["name"] == "item-#{@source.source}"))

        assert item["choice"] == %{member => @source.expected_nested}
      end

      test "embedded resource: #{source.source}", %{conn: conn} do
        field = client(@source.field)

        for item <- list_items(conn, [%{"tag" => [%{field => @source.nested}, "label"]}]) do
          assert item["tag"] == %{field => @source.expected_nested, "label" => "tag"}
        end
      end

      test "relationship: #{source.source}", %{conn: conn} do
        field = client(@source.field)

        for item <- list_items(conn, [%{"offers" => [%{field => [@source.one]}]}]) do
          assert Enum.sort(Enum.map(item["offers"], & &1[field])) ==
                   Enum.sort([@source.expected_one, @source.expected_one_2])
        end
      end
    end
  end

  describe "generic action return" do
    for source <- SubfieldSources.all() do
      @source source
      test "generic return: #{source.source}", %{conn: conn} do
        assert run(conn, %{"action" => to_string(@source.quote), "fields" => @source.nested}) ==
                 %{"success" => true, "data" => @source.expected_nested_2}

        assert run(conn, %{
                 "action" => to_string(@source.quote_list),
                 "fields" => [@source.one]
               }) ==
                 %{"success" => true, "data" => [@source.expected_one, @source.expected_one_2]}
      end

      test "inside a generic typed-map return: #{source.source}", %{conn: conn} do
        field = client(@source.field)

        assert run(conn, %{
                 "action" => "quote_summary",
                 "fields" => [%{field => [@source.one]}, "note"]
               }) ==
                 %{
                   "success" => true,
                   "data" => %{field => @source.expected_one_2, "note" => "quote"}
                 }
      end
    end
  end

  describe "inside a tuple" do
    test "a declared type in a generic tuple return", %{conn: conn} do
      assert run(conn, %{
               "action" => "quote_pair",
               "fields" => [%{"price" => ["amount"]}, "count"]
             }) == %{"success" => true, "data" => %{"price" => %{"amount" => "3"}, "count" => 3}}

      assert run(conn, %{"action" => "quote_pair", "fields" => [%{"price" => ["currency"]}]}) ==
               %{"success" => true, "data" => %{"price" => %{"currency" => "EUR"}}}
    end

    test "bare tuple output is unchanged", %{conn: conn} do
      assert run(conn, %{"action" => "quote_pair", "fields" => ["count", "price"]}) ==
               %{
                 "success" => true,
                 "data" => %{"count" => 3, "price" => SubfieldSources.get(:money).bare_2}
               }
    end
  end

  # The error type of an unknown sub-field, as 0.20's: `unknown_field` when a
  # declared field has an explicit client name (Palette's
  # `typescript_field_names/0`, Coordinates' `client_name:`), else
  # `unknown_map_field`.
  @unknown_sub_field_type %{
    money: "unknown_map_field",
    palette: "unknown_field",
    coords: "unknown_field",
    point: "unknown_map_field"
  }

  # A NewType's sub-fields are its subtype's, with the same client names or
  # renamed (BrandPalette), so its error type is its subtype's.
  @unknown_sub_field_type Map.merge(@unknown_sub_field_type, %{
                            money_nt: @unknown_sub_field_type.money,
                            palette_nt: @unknown_sub_field_type.palette,
                            coords_nt: @unknown_sub_field_type.coords,
                            point_nt: @unknown_sub_field_type.point
                          })

  describe "errors" do
    for source <- SubfieldSources.all() do
      @source source
      test "unknown sub-field error: #{source.source}", %{conn: conn} do
        field = client(@source.field)
        type = @unknown_sub_field_type[@source.source]

        error =
          first_error(conn, %{
            "action" => "list_subfield_items",
            "fields" => ["id", %{field => ["nope"]}]
          })

        assert error["type"] == type

        error = first_error(conn, %{"action" => to_string(@source.quote), "fields" => ["nope"]})
        assert error["type"] == type
      end

      test "empty sub-field list error: #{source.source}", %{conn: conn} do
        field = client(@source.field)

        for fields <- [[%{field => []}], [%{"details" => [%{field => []}]}]] do
          error =
            first_error(conn, %{"action" => "list_subfield_items", "fields" => ["id" | fields]})

          assert error["type"] == "requires_field_selection"
        end
      end
    end

    for source <- SubfieldSources.all() do
      @source source
      test "calculation with arguments errors: #{source.source}", %{conn: conn} do
        field = client(@source.calculation_with_args)
        array_field = client(@source.array_calculation_with_args)
        args = %{"pick" => "first"}

        for name <- [field, array_field] do
          select = fn fields ->
            first_error(conn, %{
              "action" => "list_subfield_items",
              "fields" => ["id", %{name => %{"args" => args, "fields" => fields}}]
            })
          end

          assert %{
                   "type" => "requires_field_selection",
                   "fields" => [^name],
                   "vars" => %{"fieldType" => "Calculation"}
                 } = select.([])

          assert select.(["nope"])["type"] == @unknown_sub_field_type[@source.source]
          assert select.(["nope"])["fields"] == ["#{name}.nope"]

          assert %{"type" => "invalid_field_selection", "path" => [^name, one]} =
                   select.([%{@source.one => ["x"]}])

          assert one == @source.one
        end
      end
    end

    test "unknown sub-field messages keep 0.19.3's wording", %{conn: conn} do
      error =
        first_error(conn, %{
          "action" => "list_subfield_items",
          "fields" => ["id", %{"price" => ["nope"]}]
        })

      assert Map.take(error, ["type", "message", "shortMessage", "vars", "fields"]) == %{
               "type" => "unknown_map_field",
               "message" => "Unknown field %{field} for map return type",
               "shortMessage" => "Unknown map field",
               "vars" => %{"field" => "price.nope"},
               "fields" => ["price.nope"]
             }

      error =
        first_error(conn, %{
          "action" => "list_subfield_items",
          "fields" => ["id", %{"palette" => ["nope"]}]
        })

      assert Map.take(error, ["type", "message", "shortMessage", "vars", "fields"]) == %{
               "type" => "unknown_field",
               "message" => "Unknown field %{field} for resource %{resource}",
               "shortMessage" => "Unknown field",
               "vars" => %{"field" => "palette.nope", "resource" => ~s("field_constrained_type")},
               "fields" => ["palette.nope"]
             }
    end

    test "a custom_type_fields entry without client names gives unknown_map_field", %{
      conn: conn
    } do
      [{Coordinates, specs}] = Application.get_env(:ash_typescript, :custom_type_fields)
      specs = Keyword.update!(specs, :accuracy, &Keyword.delete(&1, :client_name))

      TestHelpers.with_application_config(
        [{:ash_typescript, :custom_type_fields, [{Coordinates, specs}]}],
        fn ->
          error =
            first_error(conn, %{
              "action" => "list_subfield_items",
              "fields" => ["id", %{"coords" => ["nope"]}]
            })

          assert error["type"] == "unknown_map_field"
          assert error["vars"] == %{"field" => "coords.nope"}
        end
      )
    end
  end

  describe "pascal_case formatters" do
    test "sub-fields follow the formatters; explicit client names don't", %{conn: conn} do
      TestHelpers.with_application_config(
        [
          {:ash_typescript, :input_field_formatter, :pascal_case},
          {:ash_typescript, :output_field_formatter, :pascal_case}
        ],
        fn ->
          result =
            run(conn, %{
              "action" => "list_subfield_items",
              "fields" => [
                "Id",
                %{"Price" => ["Currency", "Amount"]},
                %{"Palette" => ["Primary", "accentColor"]},
                %{"Coords" => ["RecordedOn", "accuracyMeters"]}
              ]
            })

          assert %{"Success" => true, "Data" => items} = result
          assert length(items) == length(SubfieldSources.all())

          for item <- items do
            assert item["Price"] == %{"Currency" => "USD", "Amount" => "10.50"}
            assert item["Palette"] == %{"Primary" => "#fff", "accentColor" => nil}
            assert item["Coords"] == %{"RecordedOn" => "2026-12-01", "accuracyMeters" => "2.50"}
          end
        end
      )
    end
  end

  describe "typed query" do
    test "typed query runs with nested selections", %{conn: conn} do
      raw = Rpc.run_typed_query(:ash_typescript, :subfield_item_selection, %{}, conn)
      refute_selected_fields_struct(raw)

      assert %{"success" => true, "data" => items} = raw |> Jason.encode!() |> Jason.decode!()
      assert length(items) == length(SubfieldSources.all())

      for item <- items do
        assert Map.keys(item) |> Enum.sort() ==
                 [
                   "brandPalette",
                   "coords",
                   "id",
                   "offers",
                   "palette",
                   "pickPalette",
                   "point",
                   "price"
                 ]

        assert item["price"] == %{"currency" => "USD", "amount" => "10.50"}
        assert item["palette"] == %{"accentColor" => nil}

        assert item["coords"] == %{
                 "lat" => 59.91,
                 "recordedAt" => "2026-12-01T10:00:00.000000Z"
               }

        assert item["point"] == %{"x" => 1}
        assert item["brandPalette"] == %{"highlight" => nil}
        assert item["pickPalette"] == %{"accentColor" => "#f00"}

        assert Enum.sort(Enum.map(item["offers"], & &1["price"])) ==
                 [%{"amount" => "10.50"}, %{"amount" => "3"}]
      end
    end

    test "typed query verifier rejects an unknown sub-field" do
      defmodule UnknownSubfieldResource do
        use Ash.Resource,
          domain: nil,
          data_layer: Ash.DataLayer.Ets,
          extensions: [AshTypescript.Resource]

        typescript do
          type_name "UnknownSubfieldResource"
        end

        attributes do
          uuid_primary_key :id
          attribute :palette, AshTypescript.Test.Palette, public?: true
        end

        actions do
          defaults [:read]
        end
      end

      defmodule UnknownSubfieldDomain do
        use Ash.Domain,
          otp_app: :ash_typescript,
          extensions: [AshTypescript.Rpc]

        typescript_rpc do
          resource UnknownSubfieldResource do
            typed_query :list_unknown_subfield, :read do
              ts_fields_const_name "listUnknownSubfield"
              ts_result_type_name "ListUnknownSubfieldResult"
              fields [:id, %{palette: [:nope]}]
            end
          end
        end

        resources do
          resource UnknownSubfieldResource
        end
      end

      {result, _stderr} =
        ExUnit.CaptureIO.with_io(:standard_error, fn ->
          AshTypescript.Manifest.verify_for_domains([UnknownSubfieldDomain])
        end)

      assert {:error, message} = result
      assert message =~ "list_unknown_subfield"
      assert message =~ "nope"
      assert message =~ "palette"
    end
  end

  describe "extraction" do
    setup do
      %{type: TypeResolver.resolve(Untyped, [])}
    end

    defp extract_and_format(value, type, template) do
      value
      |> ResultProcessor.extract_value(type, [], template)
      |> ValueFormatter.format(type, [], :camel_case, :output)
    end

    test "untyped sub-fields are sent as produced", %{type: type} do
      meta = %{inner_key: Decimal.new("1.5"), at: ~D[2026-12-01]}
      value = %{meta: meta, tag: :x, metas: [meta], item_count: Decimal.new("2.5")}

      assert extract_and_format(value, type, [:meta, :tag, :metas, :item_count]) ==
               %{"meta" => meta, "tag" => :x, "metas" => [meta], "itemCount" => "2.5"}
    end

    test "a sub-field typed by a NewType over an unconstrained map is sent as produced",
         %{type: type} do
      extra = %{inner_key: Decimal.new("1.5")}

      assert extract_and_format(%{extra: extra}, type, [:extra]) == %{"extra" => extra}
    end

    test "a missing sub-field is nil and undeclared keys are dropped", %{type: type} do
      assert extract_and_format(%{"tag" => "t", "other" => 1}, type, [:tag, :item_count]) ==
               %{"tag" => "t", "itemCount" => nil}
    end

    test "keyword, struct and tuple values", %{type: type} do
      assert extract_and_format([item_count: Decimal.new("1"), tag: 2], type, [:item_count]) ==
               %{"itemCount" => "1"}

      assert extract_and_format(URI.parse("x"), type, [:tag]) == %{"tag" => nil}

      tuple = {%{}, :t, [], Decimal.new("4")}

      assert extract_and_format(tuple, type, [:item_count, :tag]) == %{
               "itemCount" => "4",
               "tag" => :t
             }
    end

    test "other values are normalized as primitives", %{type: type} do
      assert extract_and_format("plain", type, [:tag]) == "plain"
      assert extract_and_format([], type, [:tag]) == []
      assert extract_and_format([1, 2], type, [:tag]) == [1, 2]
    end

    test "a typed map inside a tuple is selected by sub-field" do
      type =
        TypeResolver.resolve(:tuple,
          fields: [
            inner: [type: :map, constraints: [fields: [a: [type: :integer], b: [type: :string]]]],
            n: [type: :integer]
          ]
        )

      assert extract_and_format({%{a: 1, b: "x"}, 3}, type, [
               {:inner, [:a]},
               %{field_name: :n, index: 1}
             ]) ==
               %{"inner" => %{"a" => 1}, "n" => 3}
    end

    test "nil items of an array selected by sub-field are kept, as 0.20" do
      type = TypeResolver.resolve({:array, AshMoney.Types.Money}, [])
      money = SubfieldSources.value(:money)

      assert [money, nil, money]
             |> extract_and_format(type, [:amount])
             |> Jason.encode!()
             |> Jason.decode!() == [%{"amount" => "10.50"}, nil, %{"amount" => "10.50"}]
    end

    test "nil items of a bare array are still dropped, as 0.19.3" do
      type = TypeResolver.resolve({:array, AshMoney.Types.Money}, [])
      money = SubfieldSources.value(:money)

      assert [money, nil]
             |> extract_and_format(type, [])
             |> Jason.encode!()
             |> Jason.decode!() == [SubfieldSources.get(:money).bare]
    end

    test "a SelectedFields struct encodes its values" do
      selected = struct(AshTypescript.Rpc.SelectedFields, values: %{"a" => 1})
      assert Jason.encode!(selected) == ~s({"a":1})
    end
  end
end
