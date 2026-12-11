# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Test.Palette do
  @moduledoc """
  A map-storage custom type the app owns, declaring its fields with
  `typescript_fields/0` beside its bare TypeScript type
  (`typescript_type_name/0`). `accent` has an explicit client name.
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

  def typescript_type_name, do: "CustomTypes.Palette"

  def typescript_fields do
    [primary: [type: :string, allow_nil?: false], accent: [type: :string]]
  end

  def typescript_field_names, do: %{accent: "accentColor"}
end
