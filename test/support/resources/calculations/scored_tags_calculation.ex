# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Test.ScoredTagsCalculation do
  @moduledoc """
  Returns an array of typed maps from a calculation with an argument:
  coverage for selecting and inferring array returns of complex calculations.
  """
  use Ash.Resource.Calculation

  @impl true
  def load(_query, _opts, _context), do: []

  @impl true
  def calculate(records, _opts, context) do
    multiplier = context.arguments.multiplier

    Enum.map(records, fn _record ->
      [%{tag: "work", score: 2 * multiplier}, %{tag: "home", score: multiplier}]
    end)
  end
end
