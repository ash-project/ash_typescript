# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshMoney.Types.Money do
  @moduledoc """
  Stub impersonating `AshMoney.Types.Money` without pulling ash_money (or
  ex_money) in as a dependency. The module name is what the built-in Money
  mapping keys on.

  It mirrors AshMoney's storage type (`:money_with_currency` by default) and
  its values (`%Money{}` structs, see the `Money` test stub), because the bare
  output of a Money field depends on both: a `:map` storage type and plain map
  values would send it down the key-formatting path, which real Money never
  takes.
  """
  use Ash.Type

  @impl true
  def storage_type(constraints), do: Keyword.get(constraints, :storage_type, :money_with_currency)

  # AshMoney is a composite type at its default storage; the built-in Money
  # fields must win over this composite source.
  @impl true
  def composite?(constraints),
    do: Keyword.get(constraints, :storage_type, :money_with_currency) == :money_with_currency

  @impl true
  def composite_types(_constraints),
    do: [{:currency, :currency_code, :string, []}, {:amount, :decimal, []}]

  @impl true
  def cast_input(nil, _constraints), do: {:ok, nil}
  def cast_input(%Money{} = value, _constraints), do: {:ok, value}

  def cast_input(%{amount: amount, currency: currency}, _constraints),
    do: {:ok, to_money(currency, amount)}

  def cast_input(%{"amount" => amount, "currency" => currency}, _constraints),
    do: {:ok, to_money(currency, amount)}

  def cast_input(_value, _constraints), do: :error

  @impl true
  def cast_stored(value, constraints), do: cast_input(value, constraints)

  @impl true
  def dump_to_native(nil, _constraints), do: {:ok, nil}
  def dump_to_native(%Money{} = value, _constraints), do: {:ok, value}
  def dump_to_native(value, constraints) when is_map(value), do: cast_input(value, constraints)
  def dump_to_native(_value, _constraints), do: :error

  # ex_money keeps the currency as an atom. `String.to_atom/1` on a string
  # currency is acceptable here: this module only exists in test support.
  defp to_money(currency, amount) do
    currency = if is_binary(currency), do: String.to_atom(currency), else: currency
    %Money{currency: currency, amount: Decimal.new(to_string(amount)), format_options: []}
  end
end
