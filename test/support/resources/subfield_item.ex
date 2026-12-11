# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Test.SubfieldItem do
  @moduledoc """
  Holds the declared-fields custom types of `AshTypescript.Test.SubfieldSources`
  in every position a field can take: attribute, array, typed map, typed
  struct, union member, embedded resource, relationship (`offers`),
  calculation (with and without arguments), first and list aggregate, and
  generic action return (single, array, and inside a typed map and a tuple).
  """
  use Ash.Resource,
    domain: AshTypescript.Test.Domain,
    data_layer: Ash.DataLayer.Ets,
    extensions: [AshTypescript.Resource]

  alias AshTypescript.Test.{
    BrandPalette,
    CompositePoint,
    GridPoint,
    Palette,
    PositiveMoney,
    PreciseCoordinates,
    SubfieldPickCalculation,
    SubfieldSources
  }

  alias AshTypescript.Test.ThirdParty.Coordinates

  ets do
    private? true
  end

  typescript do
    type_name "SubfieldItem"
  end

  attributes do
    uuid_primary_key :id
    attribute :name, :string, allow_nil?: false, public?: true

    attribute :price, AshMoney.Types.Money, public?: true
    attribute :palette, Palette, public?: true
    attribute :coords, Coordinates, public?: true
    attribute :point, CompositePoint, public?: true
    attribute :positive_price, PositiveMoney, public?: true
    attribute :brand_palette, BrandPalette, public?: true
    attribute :precise_coords, PreciseCoordinates, public?: true
    attribute :grid_point, GridPoint, public?: true

    attribute :prices, {:array, AshMoney.Types.Money}, public?: true
    attribute :palettes, {:array, Palette}, public?: true
    attribute :coords_list, {:array, Coordinates}, public?: true
    attribute :points, {:array, CompositePoint}, public?: true
    attribute :positive_prices, {:array, PositiveMoney}, public?: true
    attribute :brand_palettes, {:array, BrandPalette}, public?: true
    attribute :precise_coords_list, {:array, PreciseCoordinates}, public?: true
    attribute :grid_points, {:array, GridPoint}, public?: true

    attribute :details, :map do
      public? true

      constraints fields: [
                    price: [type: AshMoney.Types.Money],
                    palette: [type: Palette],
                    coords: [type: Coordinates],
                    point: [type: CompositePoint],
                    positive_price: [type: PositiveMoney],
                    brand_palette: [type: BrandPalette],
                    precise_coords: [type: PreciseCoordinates],
                    grid_point: [type: GridPoint],
                    note: [type: :string]
                  ]
    end

    attribute :summary, AshTypescript.Test.SubfieldSummary, public?: true

    attribute :choice, :union do
      public? true

      constraints types: [
                    money: [type: AshMoney.Types.Money],
                    palette: [type: Palette],
                    coords: [type: Coordinates],
                    point: [type: CompositePoint],
                    positive_money: [type: PositiveMoney],
                    brand_palette: [type: BrandPalette],
                    precise_coords: [type: PreciseCoordinates],
                    grid_point: [type: GridPoint],
                    label: [type: :string]
                  ]
    end

    attribute :tag, AshTypescript.Test.SubfieldTag, public?: true
  end

  relationships do
    has_many :offers, AshTypescript.Test.SubfieldOffer do
      public? true
    end
  end

  calculations do
    calculate :display_price, AshMoney.Types.Money, expr(price), public?: true
    calculate :display_palette, Palette, expr(palette), public?: true
    calculate :display_coords, Coordinates, expr(coords), public?: true
    calculate :display_point, CompositePoint, expr(point), public?: true
    calculate :display_positive_price, PositiveMoney, expr(positive_price), public?: true
    calculate :display_brand_palette, BrandPalette, expr(brand_palette), public?: true
    calculate :display_precise_coords, PreciseCoordinates, expr(precise_coords), public?: true
    calculate :display_grid_point, GridPoint, expr(grid_point), public?: true

    # Calculations with arguments, returning a value and an array of values
    # of each source.
    calculate :pick_price, AshMoney.Types.Money, {SubfieldPickCalculation, source: :money} do
      public? true
      argument :pick, :string, allow_nil?: false
    end

    calculate :pick_prices,
              {:array, AshMoney.Types.Money},
              {SubfieldPickCalculation, source: :money, array?: true} do
      public? true
      argument :pick, :string, allow_nil?: false
    end

    calculate :pick_palette, Palette, {SubfieldPickCalculation, source: :palette} do
      public? true
      argument :pick, :string, allow_nil?: false
    end

    calculate :pick_palettes,
              {:array, Palette},
              {SubfieldPickCalculation, source: :palette, array?: true} do
      public? true
      argument :pick, :string, allow_nil?: false
    end

    calculate :pick_coords, Coordinates, {SubfieldPickCalculation, source: :coords} do
      public? true
      argument :pick, :string, allow_nil?: false
    end

    calculate :pick_coords_list,
              {:array, Coordinates},
              {SubfieldPickCalculation, source: :coords, array?: true} do
      public? true
      argument :pick, :string, allow_nil?: false
    end

    calculate :pick_point, CompositePoint, {SubfieldPickCalculation, source: :point} do
      public? true
      argument :pick, :string, allow_nil?: false
    end

    calculate :pick_points,
              {:array, CompositePoint},
              {SubfieldPickCalculation, source: :point, array?: true} do
      public? true
      argument :pick, :string, allow_nil?: false
    end

    calculate :pick_positive_price, PositiveMoney, {SubfieldPickCalculation, source: :money_nt} do
      public? true
      argument :pick, :string, allow_nil?: false
    end

    calculate :pick_positive_prices,
              {:array, PositiveMoney},
              {SubfieldPickCalculation, source: :money_nt, array?: true} do
      public? true
      argument :pick, :string, allow_nil?: false
    end

    calculate :pick_brand_palette, BrandPalette, {SubfieldPickCalculation, source: :palette_nt} do
      public? true
      argument :pick, :string, allow_nil?: false
    end

    calculate :pick_brand_palettes,
              {:array, BrandPalette},
              {SubfieldPickCalculation, source: :palette_nt, array?: true} do
      public? true
      argument :pick, :string, allow_nil?: false
    end

    calculate :pick_precise_coords,
              PreciseCoordinates,
              {SubfieldPickCalculation, source: :coords_nt} do
      public? true
      argument :pick, :string, allow_nil?: false
    end

    calculate :pick_precise_coords_list,
              {:array, PreciseCoordinates},
              {SubfieldPickCalculation, source: :coords_nt, array?: true} do
      public? true
      argument :pick, :string, allow_nil?: false
    end

    calculate :pick_grid_point, GridPoint, {SubfieldPickCalculation, source: :point_nt} do
      public? true
      argument :pick, :string, allow_nil?: false
    end

    calculate :pick_grid_points,
              {:array, GridPoint},
              {SubfieldPickCalculation, source: :point_nt, array?: true} do
      public? true
      argument :pick, :string, allow_nil?: false
    end
  end

  aggregates do
    first :first_offer_price, :offers, :price, public?: true
    first :first_offer_palette, :offers, :palette, public?: true
    first :first_offer_coords, :offers, :coords, public?: true
    first :first_offer_point, :offers, :point, public?: true
    first :first_offer_positive_price, :offers, :positive_price, public?: true
    first :first_offer_brand_palette, :offers, :brand_palette, public?: true
    first :first_offer_precise_coords, :offers, :precise_coords, public?: true
    first :first_offer_grid_point, :offers, :grid_point, public?: true

    list :offer_prices, :offers, :price, public?: true
    list :offer_palettes, :offers, :palette, public?: true
    list :offer_coords_list, :offers, :coords, public?: true
    list :offer_points, :offers, :point, public?: true
    list :offer_positive_prices, :offers, :positive_price, public?: true
    list :offer_brand_palettes, :offers, :brand_palette, public?: true
    list :offer_precise_coords_list, :offers, :precise_coords, public?: true
    list :offer_grid_points, :offers, :grid_point, public?: true
  end

  actions do
    defaults [:read]

    create :create do
      primary? true

      accept [
        :name,
        :price,
        :palette,
        :coords,
        :point,
        :prices,
        :palettes,
        :coords_list,
        :points,
        :positive_price,
        :brand_palette,
        :precise_coords,
        :grid_point,
        :positive_prices,
        :brand_palettes,
        :precise_coords_list,
        :grid_points,
        :details,
        :summary,
        :choice,
        :tag
      ]
    end

    action :quote_price, AshMoney.Types.Money do
      run fn _input, _context -> {:ok, SubfieldSources.value_2(:money)} end
    end

    action :quote_palette, Palette do
      run fn _input, _context -> {:ok, SubfieldSources.value_2(:palette)} end
    end

    action :quote_coords, Coordinates do
      run fn _input, _context -> {:ok, SubfieldSources.value_2(:coords)} end
    end

    action :quote_point, CompositePoint do
      run fn _input, _context -> {:ok, SubfieldSources.value_2(:point)} end
    end

    action :quote_prices, {:array, AshMoney.Types.Money} do
      run fn _input, _context -> {:ok, SubfieldSources.values(:money)} end
    end

    action :quote_palettes, {:array, Palette} do
      run fn _input, _context -> {:ok, SubfieldSources.values(:palette)} end
    end

    action :quote_coords_list, {:array, Coordinates} do
      run fn _input, _context -> {:ok, SubfieldSources.values(:coords)} end
    end

    action :quote_points, {:array, CompositePoint} do
      run fn _input, _context -> {:ok, SubfieldSources.values(:point)} end
    end

    action :quote_positive_price, PositiveMoney do
      run fn _input, _context -> {:ok, SubfieldSources.value_2(:money_nt)} end
    end

    action :quote_brand_palette, BrandPalette do
      run fn _input, _context -> {:ok, SubfieldSources.value_2(:palette_nt)} end
    end

    action :quote_precise_coords, PreciseCoordinates do
      run fn _input, _context -> {:ok, SubfieldSources.value_2(:coords_nt)} end
    end

    action :quote_grid_point, GridPoint do
      run fn _input, _context -> {:ok, SubfieldSources.value_2(:point_nt)} end
    end

    action :quote_positive_prices, {:array, PositiveMoney} do
      run fn _input, _context -> {:ok, SubfieldSources.values(:money_nt)} end
    end

    action :quote_brand_palettes, {:array, BrandPalette} do
      run fn _input, _context -> {:ok, SubfieldSources.values(:palette_nt)} end
    end

    action :quote_precise_coords_list, {:array, PreciseCoordinates} do
      run fn _input, _context -> {:ok, SubfieldSources.values(:coords_nt)} end
    end

    action :quote_grid_points, {:array, GridPoint} do
      run fn _input, _context -> {:ok, SubfieldSources.values(:point_nt)} end
    end

    action :quote_pair, :tuple do
      constraints fields: [
                    price: [type: AshMoney.Types.Money, allow_nil?: false],
                    count: [type: :integer, allow_nil?: false]
                  ]

      run fn _input, _context -> {:ok, {SubfieldSources.value_2(:money), 3}} end
    end

    action :quote_summary, :map do
      constraints fields: [
                    price: [type: AshMoney.Types.Money, allow_nil?: false],
                    palette: [type: Palette, allow_nil?: false],
                    coords: [type: Coordinates, allow_nil?: false],
                    point: [type: CompositePoint, allow_nil?: false],
                    positive_price: [type: PositiveMoney, allow_nil?: false],
                    brand_palette: [type: BrandPalette, allow_nil?: false],
                    precise_coords: [type: PreciseCoordinates, allow_nil?: false],
                    grid_point: [type: GridPoint, allow_nil?: false],
                    note: [type: :string]
                  ]

      run fn _input, _context ->
        {:ok,
         %{
           price: SubfieldSources.value_2(:money),
           palette: SubfieldSources.value_2(:palette),
           coords: SubfieldSources.value_2(:coords),
           point: SubfieldSources.value_2(:point),
           positive_price: SubfieldSources.value_2(:money_nt),
           brand_palette: SubfieldSources.value_2(:palette_nt),
           precise_coords: SubfieldSources.value_2(:coords_nt),
           grid_point: SubfieldSources.value_2(:point_nt),
           note: "quote",
           internal: "secret"
         }}
      end
    end
  end
end
