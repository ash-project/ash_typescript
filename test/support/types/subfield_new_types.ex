# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

# NewTypes over the declared-fields custom types of
# `AshTypescript.Test.SubfieldSources`, one per source: each inherits its
# subtype's declared fields. A NewType needs its own bare TypeScript type in
# 0.19 (`typescript_type_name/0`), as its subtype does.

defmodule AshTypescript.Test.PositiveMoney do
  @moduledoc "A NewType over built-in Money (`AshMoney.Types.Money`)."
  use Ash.Type.NewType, subtype_of: AshMoney.Types.Money

  def typescript_type_name, do: "CustomTypes.PositiveMoney"
end

defmodule AshTypescript.Test.BrandPalette do
  @moduledoc """
  A NewType over `AshTypescript.Test.Palette` (`typescript_fields/0`). Its own
  `typescript_field_names/0` wins over Palette's: `accent` is `highlight`, not
  Palette's `accentColor`.
  """
  use Ash.Type.NewType, subtype_of: AshTypescript.Test.Palette

  def typescript_type_name, do: "CustomTypes.Palette"

  def typescript_field_names, do: %{accent: "highlight"}
end

defmodule AshTypescript.Test.PreciseCoordinates do
  @moduledoc """
  A NewType over `AshTypescript.Test.ThirdParty.Coordinates`, whose fields a
  `custom_type_fields` config entry declares.
  """
  use Ash.Type.NewType, subtype_of: AshTypescript.Test.ThirdParty.Coordinates

  def typescript_type_name, do: "CustomTypes.Coordinates"
end

defmodule AshTypescript.Test.GridPoint do
  @moduledoc """
  A NewType over `AshTypescript.Test.CompositePoint` (`composite_types/1`).
  """
  use Ash.Type.NewType, subtype_of: AshTypescript.Test.CompositePoint

  def typescript_type_name, do: "CustomTypes.CompositePoint"
end
