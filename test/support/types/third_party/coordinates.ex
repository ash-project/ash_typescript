# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Test.ThirdParty.Coordinates do
  @moduledoc """
  A map-storage custom type standing in for one from a third-party library:
  it has no ash_typescript callbacks. Its bare TypeScript type comes from a
  `type_mapping_overrides` entry in `config/config.exs`, and its declared
  fields from a `custom_type_fields` entry there.

  Its values carry `lat`, `lng` (floats), `recorded_on` (`Date`),
  `recorded_at` (`DateTime`), `source` (atom), `accuracy` (`Decimal`) and
  `internal` (a string no declaration lists).
  """
  use Ash.Type

  @impl true
  def storage_type(_), do: :map

  @impl true
  def cast_input(value, _), do: AshTypescript.Test.MapValue.cast(value)

  @impl true
  def cast_stored(value, _), do: AshTypescript.Test.MapValue.cast(value)

  @impl true
  def dump_to_native(value, _), do: AshTypescript.Test.MapValue.cast(value)

  @impl true
  def apply_constraints(value, _constraints), do: {:ok, value}
end
