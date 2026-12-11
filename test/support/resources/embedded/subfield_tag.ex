# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Test.SubfieldTag do
  @moduledoc """
  Embedded resource holding one field of each declared-fields custom type
  (see `AshTypescript.Test.SubfieldSources`): the embedded-resource position
  of `AshTypescript.Test.SubfieldItem`.
  """
  use Ash.Resource,
    data_layer: :embedded,
    domain: nil,
    extensions: [AshTypescript.Resource]

  typescript do
    type_name "SubfieldTag"
  end

  attributes do
    attribute :price, AshMoney.Types.Money, public?: true
    attribute :palette, AshTypescript.Test.Palette, public?: true
    attribute :coords, AshTypescript.Test.ThirdParty.Coordinates, public?: true
    attribute :point, AshTypescript.Test.CompositePoint, public?: true
    attribute :positive_price, AshTypescript.Test.PositiveMoney, public?: true
    attribute :brand_palette, AshTypescript.Test.BrandPalette, public?: true
    attribute :precise_coords, AshTypescript.Test.PreciseCoordinates, public?: true
    attribute :grid_point, AshTypescript.Test.GridPoint, public?: true
    attribute :label, :string, public?: true
  end
end
