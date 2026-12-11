# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.CustomTypeBareSelectionTest do
  @moduledoc """
  Pins what a bare (unselected) field of a map-like custom type returns, for
  every source of declared fields (`AshTypescript.Test.SubfieldSources`) in
  every position. These are characterization tests of 0.19.3's output: bare
  selection must keep returning exactly this once sub-field selection exists.

  The bare format depends on the type's storage:

  - Money (`:money_with_currency`, `%Money{}` values) is passed through as a
    scalar: the struct's fields, with atom keys until the JSON round trip, so
    `format_options` is included and keys are never formatted.
  - Map-storage types (Palette, Coordinates, CompositePoint) get their keys
    formatted by the output formatter, undeclared keys included, with no
    `typescript_field_names/0` rename.
  - A NewType over one of these returns exactly what its subtype returns.

  A calculation with arguments selected with `args` only returns the bare
  value too.
  """
  use ExUnit.Case, async: false

  alias AshTypescript.FieldFormatter
  alias AshTypescript.Rpc
  alias AshTypescript.Test.{SubfieldItem, SubfieldOffer, SubfieldSources, TestHelpers}

  # The pascal_case test changes the global formatters.
  setup_all do
    TestHelpers.restore_application_env_on_exit([:input_field_formatter, :output_field_formatter])
  end

  # Private ETS tables belong to the test process, so the records are created
  # per test.
  setup do
    items =
      Map.new(SubfieldSources.all(), fn source ->
        item =
          Ash.create!(
            SubfieldItem,
            item_input(source),
            authorize?: false
          )

        for value <- [:value, :value_2] do
          Ash.create!(
            SubfieldOffer,
            Map.put(field_values(value), :subfield_item_id, item.id),
            authorize?: false
          )
        end

        {source.source, item}
      end)

    %{conn: TestHelpers.build_rpc_conn(), items: items}
  end

  # Every item holds each source's `value` in every attribute position; the
  # union member is the item's own source.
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

  defp client(name, formatter \\ :camel_case),
    do: FieldFormatter.format_field_name(name, formatter)

  defp run(conn, params) do
    conn
    |> then(&Rpc.run_action(:ash_typescript, &1, params))
    |> Jason.encode!()
    |> Jason.decode!()
  end

  defp list_items(conn, fields) do
    result = run(conn, %{"action" => "list_subfield_items", "fields" => ["name" | fields]})
    assert %{"success" => true, "data" => data} = result
    assert length(data) == length(SubfieldSources.all())
    data
  end

  describe "attribute" do
    for source <- SubfieldSources.all() do
      @source source
      test "bare attribute: #{source.source}", %{conn: conn} do
        field = client(@source.field)

        for item <- list_items(conn, [field]) do
          assert item[field] == @source.bare
        end
      end
    end
  end

  describe "array" do
    for source <- SubfieldSources.all() do
      @source source
      test "bare array: #{source.source}", %{conn: conn} do
        field = client(@source.array_field)

        for item <- list_items(conn, [field]) do
          assert item[field] == [@source.bare, @source.bare_2]
        end
      end
    end
  end

  describe "calculation" do
    for source <- SubfieldSources.all() do
      @source source
      test "bare calculation: #{source.source}", %{conn: conn} do
        field = client(@source.calculation)

        for item <- list_items(conn, [field]) do
          assert item[field] == @source.bare
        end
      end
    end
  end

  describe "calculation with arguments" do
    for source <- SubfieldSources.all() do
      @source source
      test "bare calculation with arguments: #{source.source}", %{conn: conn} do
        field = client(@source.calculation_with_args)
        array_field = client(@source.array_calculation_with_args)

        selection = [
          %{field => %{"args" => %{"pick" => "second"}}},
          %{array_field => %{"args" => %{"pick" => "first"}}}
        ]

        for item <- list_items(conn, selection) do
          assert item[field] == @source.bare_2
          assert item[array_field] == [@source.bare, @source.bare_2]
        end
      end
    end
  end

  describe "aggregates" do
    for source <- SubfieldSources.all() do
      @source source
      test "bare first aggregate: #{source.source}", %{conn: conn} do
        field = client(@source.first_aggregate)

        for item <- list_items(conn, [field]) do
          assert item[field] in [@source.bare, @source.bare_2]
        end
      end

      test "bare list aggregate: #{source.source}", %{conn: conn} do
        field = client(@source.list_aggregate)

        for item <- list_items(conn, [field]) do
          assert Enum.sort(item[field]) == Enum.sort([@source.bare, @source.bare_2])
        end
      end
    end
  end

  describe "typed map" do
    for source <- SubfieldSources.all() do
      @source source
      test "bare inside a typed map: #{source.source}", %{conn: conn} do
        field = client(@source.field)

        for item <- list_items(conn, [%{"details" => [field, "note"]}]) do
          assert item["details"] == %{field => @source.bare, "note" => "details"}
        end
      end
    end
  end

  describe "typed struct" do
    for source <- SubfieldSources.all() do
      @source source
      test "bare inside a typed struct: #{source.source}", %{conn: conn} do
        field = client(@source.field)

        for item <- list_items(conn, [%{"summary" => [field]}]) do
          assert item["summary"] == %{field => @source.bare}
        end
      end
    end
  end

  describe "union member" do
    for source <- SubfieldSources.all() do
      @source source
      test "bare union member: #{source.source}", %{conn: conn} do
        member = client(@source.member)
        items = list_items(conn, [%{"choice" => [member]}])
        item = Enum.find(items, &(&1["name"] == "item-#{@source.source}"))

        assert item["choice"] == %{member => @source.bare}
      end
    end
  end

  describe "embedded resource" do
    for source <- SubfieldSources.all() do
      @source source
      test "bare inside an embedded resource: #{source.source}", %{conn: conn} do
        field = client(@source.field)

        for item <- list_items(conn, [%{"tag" => [field]}]) do
          assert item["tag"] == %{field => @source.bare}
        end
      end
    end
  end

  describe "relationship" do
    for source <- SubfieldSources.all() do
      @source source
      test "bare through a relationship: #{source.source}", %{conn: conn} do
        field = client(@source.field)

        for item <- list_items(conn, [%{"offers" => [field]}]) do
          assert Enum.sort(Enum.map(item["offers"], & &1[field])) ==
                   Enum.sort([@source.bare, @source.bare_2])
        end
      end
    end
  end

  describe "generic action return" do
    for source <- SubfieldSources.all() do
      @source source
      test "bare generic return: #{source.source}", %{conn: conn} do
        assert run(conn, %{"action" => to_string(@source.quote)}) ==
                 %{"success" => true, "data" => @source.bare_2}

        assert run(conn, %{"action" => to_string(@source.quote_list)}) ==
                 %{"success" => true, "data" => [@source.bare, @source.bare_2]}
      end

      test "empty fields on a generic return is bare: #{source.source}", %{conn: conn} do
        assert run(conn, %{"action" => to_string(@source.quote), "fields" => []}) ==
                 %{"success" => true, "data" => @source.bare_2}

        assert run(conn, %{"action" => to_string(@source.quote_list), "fields" => []}) ==
                 %{"success" => true, "data" => [@source.bare, @source.bare_2]}
      end

      test "bare inside a generic typed-map return: #{source.source}", %{conn: conn} do
        field = client(@source.field)

        assert run(conn, %{"action" => "quote_summary", "fields" => [field, "note"]}) ==
                 %{"success" => true, "data" => %{field => @source.bare_2, "note" => "quote"}}
      end
    end
  end

  describe "pascal_case formatters" do
    # Money keeps its keys; map-storage keys follow the output formatter.
    @pascal_bare %{
      money: %{"currency" => "USD", "amount" => "10.50", "format_options" => []},
      palette: %{"Primary" => "#fff", "Accent" => nil},
      coords: %{
        "Lat" => 59.91,
        "Lng" => 10.75,
        "RecordedOn" => "2026-12-01",
        "RecordedAt" => "2026-12-01T10:00:00.000000Z",
        "Source" => "gps",
        "Accuracy" => "2.50",
        "Internal" => "x"
      },
      point: %{"X" => 1, "Y" => 2}
    }

    # A NewType's bare value is its subtype's.
    @pascal_bare Map.merge(@pascal_bare, %{
                   money_nt: @pascal_bare.money,
                   palette_nt: @pascal_bare.palette,
                   coords_nt: @pascal_bare.coords,
                   point_nt: @pascal_bare.point
                 })

    for source <- SubfieldSources.all() do
      @source source
      test "bare under pascal_case: #{source.source}", %{conn: conn} do
        field = client(@source.field, :pascal_case)

        TestHelpers.with_application_config(
          [
            {:ash_typescript, :input_field_formatter, :pascal_case},
            {:ash_typescript, :output_field_formatter, :pascal_case}
          ],
          fn ->
            result =
              run(conn, %{"action" => "list_subfield_items", "fields" => ["Id", field]})

            assert %{"Success" => true, "Data" => items} = result
            assert length(items) == length(SubfieldSources.all())

            for item <- items do
              assert item[field] == @pascal_bare[@source.source]
            end
          end
        )
      end
    end
  end
end
