# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Test.SubfieldSources do
  @moduledoc """
  One entry per source of declared custom type fields, shared by the
  sub-field selection fixtures (`AshTypescript.Test.SubfieldItem` and
  friends) and the tests that loop over them, so every source runs in every
  position.

  - `:money`: built-in Money (`AshMoney.Types.Money`)
  - `:palette`: `typescript_fields/0` (`AshTypescript.Test.Palette`)
  - `:coords`: `custom_type_fields` config
    (`AshTypescript.Test.ThirdParty.Coordinates`)
  - `:point`: `composite_types/1` (`AshTypescript.Test.CompositePoint`)
  - `:money_nt`, `:palette_nt`, `:coords_nt`, `:point_nt`: a NewType over
    each of those (`AshTypescript.Test.PositiveMoney`, `BrandPalette`,
    `PreciseCoordinates`, `GridPoint`), inheriting its subtype's declared
    fields. `BrandPalette`'s own `typescript_field_names/0` renames
    `accent` to `highlight`.

  Keys of each entry:

  - `field`, `array_field`, `calculation`, `calculation_with_args`,
    `array_calculation_with_args`, `first_aggregate`, `list_aggregate`,
    `member` (in `SubfieldItem.choice`), `quote`, `quote_list`: the
    source's field, action and member names, as atoms. The calculations
    with arguments (`AshTypescript.Test.SubfieldPickCalculation`) take a
    `pick` argument: `"first"` returns `value` (`[value, value_2]`), else
    `value_2` (`[value_2, value]`)
  - `type`: the custom type module
  - `value`, `value_2`: two values of the type
  - `bare`, `bare_2`: `value` / `value_2` as the bare (unselected) wire
    format returns them, after a JSON round trip
  - `nested`, `one`: a selection of every declared sub-field and of one,
    by client name
  - `expected_nested`, `expected_one`: what those selections of `value`
    return, after a JSON round trip (0.20's output)
  - `expected_nested_2`, `expected_one_2`: the same for `value_2`
  """

  alias AshTypescript.Test.{
    BrandPalette,
    CompositePoint,
    GridPoint,
    Palette,
    PositiveMoney,
    PreciseCoordinates
  }

  alias AshTypescript.Test.ThirdParty.Coordinates

  @doc "Every source entry."
  def all, do: [money(), palette(), coords(), point()] ++ new_types()

  @doc "The entries of the NewTypes over the other sources' types."
  def new_types, do: [money_nt(), palette_nt(), coords_nt(), point_nt()]

  @doc "The entry of one source (`:money`, `:palette`, …, `:point_nt`)."
  def get(source), do: Enum.find(all(), &(&1.source == source))

  @doc "The value of one source, for fixture actions."
  def value(source), do: get(source).value

  @doc "The second value of one source, for fixture actions."
  def value_2(source), do: get(source).value_2

  @doc "Both values of one source, for fixture actions returning an array."
  def values(source), do: [value(source), value_2(source)]

  defp money do
    %{
      source: :money,
      type: AshMoney.Types.Money,
      field: :price,
      array_field: :prices,
      calculation: :display_price,
      calculation_with_args: :pick_price,
      array_calculation_with_args: :pick_prices,
      first_aggregate: :first_offer_price,
      list_aggregate: :offer_prices,
      member: :money,
      quote: :quote_price,
      quote_list: :quote_prices,
      value: %Money{currency: :USD, amount: Decimal.new("10.50")},
      value_2: %Money{currency: :EUR, amount: Decimal.new("3")},
      bare: %{"currency" => "USD", "amount" => "10.50", "format_options" => []},
      bare_2: %{"currency" => "EUR", "amount" => "3", "format_options" => []},
      nested: ["currency", "amount"],
      one: "amount",
      expected_nested: %{"currency" => "USD", "amount" => "10.50"},
      expected_one: %{"amount" => "10.50"},
      expected_nested_2: %{"currency" => "EUR", "amount" => "3"},
      expected_one_2: %{"amount" => "3"}
    }
  end

  defp palette do
    %{
      source: :palette,
      type: Palette,
      field: :palette,
      array_field: :palettes,
      calculation: :display_palette,
      calculation_with_args: :pick_palette,
      array_calculation_with_args: :pick_palettes,
      first_aggregate: :first_offer_palette,
      list_aggregate: :offer_palettes,
      member: :palette,
      quote: :quote_palette,
      quote_list: :quote_palettes,
      value: %{primary: "#fff", accent: nil},
      value_2: %{primary: "#000", accent: "#f00"},
      bare: %{"primary" => "#fff", "accent" => nil},
      bare_2: %{"primary" => "#000", "accent" => "#f00"},
      nested: ["primary", "accentColor"],
      one: "primary",
      expected_nested: %{"primary" => "#fff", "accentColor" => nil},
      expected_one: %{"primary" => "#fff"},
      expected_nested_2: %{"primary" => "#000", "accentColor" => "#f00"},
      expected_one_2: %{"primary" => "#000"}
    }
  end

  defp coords do
    %{
      source: :coords,
      type: Coordinates,
      field: :coords,
      array_field: :coords_list,
      calculation: :display_coords,
      calculation_with_args: :pick_coords,
      array_calculation_with_args: :pick_coords_list,
      first_aggregate: :first_offer_coords,
      list_aggregate: :offer_coords_list,
      member: :coords,
      quote: :quote_coords,
      quote_list: :quote_coords_list,
      value: %{
        lat: 59.91,
        lng: 10.75,
        recorded_on: ~D[2026-12-01],
        recorded_at: ~U[2026-12-01 10:00:00.000000Z],
        source: :gps,
        accuracy: Decimal.new("2.50"),
        internal: "x"
      },
      value_2: %{
        lat: 60.39,
        lng: 5.32,
        recorded_on: ~D[2026-12-02],
        recorded_at: ~U[2026-12-02 08:30:00.000000Z],
        source: :manual,
        accuracy: Decimal.new("10"),
        internal: "y"
      },
      bare: %{
        "lat" => 59.91,
        "lng" => 10.75,
        "recordedOn" => "2026-12-01",
        "recordedAt" => "2026-12-01T10:00:00.000000Z",
        "source" => "gps",
        "accuracy" => "2.50",
        "internal" => "x"
      },
      bare_2: %{
        "lat" => 60.39,
        "lng" => 5.32,
        "recordedOn" => "2026-12-02",
        "recordedAt" => "2026-12-02T08:30:00.000000Z",
        "source" => "manual",
        "accuracy" => "10",
        "internal" => "y"
      },
      nested: ["lat", "lng", "recordedOn", "recordedAt", "source", "accuracyMeters"],
      one: "lat",
      expected_nested: %{
        "lat" => 59.91,
        "lng" => 10.75,
        "recordedOn" => "2026-12-01",
        "recordedAt" => "2026-12-01T10:00:00.000000Z",
        "source" => "gps",
        "accuracyMeters" => "2.50"
      },
      expected_one: %{"lat" => 59.91},
      expected_nested_2: %{
        "lat" => 60.39,
        "lng" => 5.32,
        "recordedOn" => "2026-12-02",
        "recordedAt" => "2026-12-02T08:30:00.000000Z",
        "source" => "manual",
        "accuracyMeters" => "10"
      },
      expected_one_2: %{"lat" => 60.39}
    }
  end

  defp point do
    %{
      source: :point,
      type: CompositePoint,
      field: :point,
      array_field: :points,
      calculation: :display_point,
      calculation_with_args: :pick_point,
      array_calculation_with_args: :pick_points,
      first_aggregate: :first_offer_point,
      list_aggregate: :offer_points,
      member: :point,
      quote: :quote_point,
      quote_list: :quote_points,
      value: %{x: 1, y: 2},
      value_2: %{x: 3, y: 4},
      bare: %{"x" => 1, "y" => 2},
      bare_2: %{"x" => 3, "y" => 4},
      nested: ["x", "y"],
      one: "x",
      expected_nested: %{"x" => 1, "y" => 2},
      expected_one: %{"x" => 1},
      expected_nested_2: %{"x" => 3, "y" => 4},
      expected_one_2: %{"x" => 3}
    }
  end

  defp money_nt do
    new_type(money(), :money_nt, PositiveMoney,
      field: :positive_price,
      array_field: :positive_prices,
      calculation: :display_positive_price,
      calculation_with_args: :pick_positive_price,
      array_calculation_with_args: :pick_positive_prices,
      first_aggregate: :first_offer_positive_price,
      list_aggregate: :offer_positive_prices,
      member: :positive_money,
      quote: :quote_positive_price,
      quote_list: :quote_positive_prices
    )
  end

  defp palette_nt do
    palette()
    |> new_type(:palette_nt, BrandPalette,
      field: :brand_palette,
      array_field: :brand_palettes,
      calculation: :display_brand_palette,
      calculation_with_args: :pick_brand_palette,
      array_calculation_with_args: :pick_brand_palettes,
      first_aggregate: :first_offer_brand_palette,
      list_aggregate: :offer_brand_palettes,
      member: :brand_palette,
      quote: :quote_brand_palette,
      quote_list: :quote_brand_palettes
    )
    |> Map.merge(%{
      nested: ["primary", "highlight"],
      expected_nested: %{"primary" => "#fff", "highlight" => nil},
      expected_nested_2: %{"primary" => "#000", "highlight" => "#f00"}
    })
  end

  defp coords_nt do
    new_type(coords(), :coords_nt, PreciseCoordinates,
      field: :precise_coords,
      array_field: :precise_coords_list,
      calculation: :display_precise_coords,
      calculation_with_args: :pick_precise_coords,
      array_calculation_with_args: :pick_precise_coords_list,
      first_aggregate: :first_offer_precise_coords,
      list_aggregate: :offer_precise_coords_list,
      member: :precise_coords,
      quote: :quote_precise_coords,
      quote_list: :quote_precise_coords_list
    )
  end

  defp point_nt do
    new_type(point(), :point_nt, GridPoint,
      field: :grid_point,
      array_field: :grid_points,
      calculation: :display_grid_point,
      calculation_with_args: :pick_grid_point,
      array_calculation_with_args: :pick_grid_points,
      first_aggregate: :first_offer_grid_point,
      list_aggregate: :offer_grid_points,
      member: :grid_point,
      quote: :quote_grid_point,
      quote_list: :quote_grid_points
    )
  end

  # A NewType's entry: its subtype's values, bare and nested outputs, under
  # its own names.
  defp new_type(subtype_entry, source, type, names) do
    Map.merge(subtype_entry, Map.new([source: source, type: type] ++ names))
  end
end
