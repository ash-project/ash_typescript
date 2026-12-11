# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Test.SubfieldPickCalculation do
  @moduledoc """
  A calculation with a `pick` argument returning a value of one source of
  `AshTypescript.Test.SubfieldSources`: `value` for `"first"`, else
  `value_2`. With `array?: true` it returns both values, `value` first for
  `"first"`, else `value_2` first.
  """
  use Ash.Resource.Calculation

  alias AshTypescript.Test.SubfieldSources

  @impl true
  def init(opts) do
    if is_atom(opts[:source]), do: {:ok, opts}, else: {:error, "source must be an atom"}
  end

  @impl true
  def calculate(records, opts, %{arguments: %{pick: pick}}) do
    source = opts[:source]
    first? = pick == "first"

    value =
      case {opts[:array?], first?} do
        {true, true} -> SubfieldSources.values(source)
        {true, false} -> Enum.reverse(SubfieldSources.values(source))
        {_, true} -> SubfieldSources.value(source)
        {_, false} -> SubfieldSources.value_2(source)
      end

    Enum.map(records, fn _record -> value end)
  end
end
