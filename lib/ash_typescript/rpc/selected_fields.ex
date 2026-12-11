# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.SelectedFields do
  @moduledoc """
  The extracted value of a custom type selected by sub-field
  (`{ price: ["amount"] }`, see `AshTypescript.TypeSystem.CustomTypeFields`):
  the selected fields' values, keyed by their client names, as 0.20 returns
  them.

  `AshTypescript.Rpc.ResultProcessor` wraps the selected fields in this struct
  and `AshTypescript.Rpc.ValueFormatter` unwraps it. The wrapper tells a
  nested value apart from a bare one of the same type: the formatter formats
  the keys of a bare map-storage value, and must leave a nested value's keys
  (explicit client names) and untyped sub-field values as they are.

  Its `Jason.Encoder` encodes `values`, should a struct ever reach the JSON
  encoder without going through the formatter.
  """

  @enforce_keys [:values]
  defstruct values: %{}

  @type t :: %__MODULE__{values: %{String.t() => term()}}

  defimpl Jason.Encoder do
    def encode(%{values: values}, opts), do: Jason.Encode.map(values, opts)
  end
end
