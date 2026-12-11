# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Test.CompositePoint do
  @moduledoc """
  A composite custom type (`composite?/1` + `composite_types/1`) stored as a
  map: its `composite_types/1` entries are its fields. Its bare TypeScript
  type comes from `typescript_type_name/0`.
  """
  use Ash.Type

  @impl true
  def storage_type(_), do: :map

  @impl true
  def composite?(_), do: true

  @impl true
  def composite_types(_), do: [{:x, :x, :integer, []}, {:y, :y, :integer, []}]

  @impl true
  def cast_input(value, _), do: AshTypescript.Test.MapValue.cast(value)

  @impl true
  def cast_stored(value, _), do: AshTypescript.Test.MapValue.cast(value)

  @impl true
  def dump_to_native(value, _), do: AshTypescript.Test.MapValue.cast(value)

  @impl true
  def apply_constraints(value, _constraints), do: {:ok, value}

  def typescript_type_name, do: "CustomTypes.CompositePoint"
end
