# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.TypeSystem.MoneyStubTest do
  @moduledoc """
  The `AshMoney.Types.Money` test stub must behave like the real AshMoney type
  (struct values, `:money_with_currency` storage), because the bare output of a
  Money field depends on both.
  """
  use ExUnit.Case, async: true

  test "casts a string-keyed map to a %Money{} struct" do
    assert Ash.Type.cast_input(
             AshMoney.Types.Money,
             %{"currency" => "USD", "amount" => "10.50"},
             []
           ) ==
             {:ok, %Money{currency: :USD, amount: Decimal.new("10.50"), format_options: []}}
  end

  test "keeps a %Money{} as is" do
    money = %Money{currency: :EUR, amount: Decimal.new("3")}

    assert Ash.Type.cast_input(AshMoney.Types.Money, money, []) == {:ok, money}
  end

  test "storage type is :money_with_currency like AshMoney" do
    assert Ash.Type.storage_type(AshMoney.Types.Money) == :money_with_currency
  end
end
