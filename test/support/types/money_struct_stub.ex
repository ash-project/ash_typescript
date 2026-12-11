# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule Money do
  @moduledoc """
  Test stand-in for ex_money's `%Money{}` struct, the value
  `AshMoney.Types.Money` casts to, so the test suite needs neither ex_money
  nor ash_money as a dependency.

  It has ex_money's fields and its `Jason.Encoder`, which encodes only
  `currency` and `amount`.
  """
  defstruct currency: nil, amount: nil, format_options: []

  @type t :: %__MODULE__{currency: atom(), amount: Decimal.t(), format_options: keyword()}

  defimpl Jason.Encoder do
    def encode(money, opts) do
      money
      |> Map.take([:currency, :amount])
      |> Jason.Encode.map(opts)
    end
  end
end
