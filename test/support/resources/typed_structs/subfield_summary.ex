# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Test.SubfieldSummary do
  @moduledoc """
  Typed struct holding one field of each declared-fields custom type (see
  `AshTypescript.Test.SubfieldSources`): the typed-struct position of
  `AshTypescript.Test.SubfieldItem`.
  """
  use Ash.TypedStruct

  typed_struct do
    field(:price, AshMoney.Types.Money)
    field(:palette, AshTypescript.Test.Palette)
    field(:coords, AshTypescript.Test.ThirdParty.Coordinates)
    field(:point, AshTypescript.Test.CompositePoint)
    field(:positive_price, AshTypescript.Test.PositiveMoney)
    field(:brand_palette, AshTypescript.Test.BrandPalette)
    field(:precise_coords, AshTypescript.Test.PreciseCoordinates)
    field(:grid_point, AshTypescript.Test.GridPoint)
    field(:label, :string)
  end
end
