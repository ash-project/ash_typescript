# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Test.SubfieldOffer do
  @moduledoc """
  Holds one field of each declared-fields custom type (see
  `AshTypescript.Test.SubfieldSources`): the relationship and aggregate
  positions of `AshTypescript.Test.SubfieldItem`.
  """
  use Ash.Resource,
    domain: AshTypescript.Test.Domain,
    data_layer: Ash.DataLayer.Ets,
    extensions: [AshTypescript.Resource]

  ets do
    private? true
  end

  typescript do
    type_name "SubfieldOffer"
  end

  attributes do
    uuid_primary_key :id
    attribute :price, AshMoney.Types.Money, public?: true
    attribute :palette, AshTypescript.Test.Palette, public?: true
    attribute :coords, AshTypescript.Test.ThirdParty.Coordinates, public?: true
    attribute :point, AshTypescript.Test.CompositePoint, public?: true
    attribute :positive_price, AshTypescript.Test.PositiveMoney, public?: true
    attribute :brand_palette, AshTypescript.Test.BrandPalette, public?: true
    attribute :precise_coords, AshTypescript.Test.PreciseCoordinates, public?: true
    attribute :grid_point, AshTypescript.Test.GridPoint, public?: true
  end

  relationships do
    belongs_to :subfield_item, AshTypescript.Test.SubfieldItem do
      public? true
      attribute_writable? true
    end
  end

  actions do
    defaults [:read, create: :*]
  end
end
