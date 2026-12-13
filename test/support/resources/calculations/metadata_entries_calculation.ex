# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Test.MetadataEntriesCalculation do
  @moduledoc """
  Returns a nilable array of embedded resources from a calculation with an
  argument: coverage for selecting and inferring array returns of complex
  calculations.
  """
  use Ash.Resource.Calculation

  @impl true
  def load(_query, _opts, _context), do: []

  @impl true
  def calculate(records, _opts, context) do
    category = context.arguments.category

    Enum.map(records, fn _record ->
      [
        %AshTypescript.Test.TodoMetadata{category: category, priority_score: 80},
        %AshTypescript.Test.TodoMetadata{category: category, priority_score: 20}
      ]
    end)
  end
end
