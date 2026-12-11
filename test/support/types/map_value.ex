# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Test.MapValue do
  @moduledoc """
  The casting shared by the map-storage test types of sub-field selection
  (Palette, Coordinates, CompositePoint): any map is accepted and kept with
  atom keys.
  """

  @doc "Casts `nil` or a map (string or atom keys) to an atom-keyed map."
  @spec cast(term()) :: {:ok, map() | nil} | {:error, String.t()}
  def cast(nil), do: {:ok, nil}

  # `String.to_atom/1` is acceptable here: this module only exists in test support.
  def cast(value) when is_map(value) do
    {:ok,
     Map.new(value, fn
       {key, value} when is_binary(key) -> {String.to_atom(key), value}
       pair -> pair
     end)}
  end

  def cast(_), do: {:error, "must be a map"}
end
