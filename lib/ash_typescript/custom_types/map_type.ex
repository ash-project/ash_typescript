# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.CustomTypes.MapType do
  @moduledoc """
  A `map` entry of a manifest module's `custom_types` section, or a built-in
  map (`AshTypescript.CustomTypes.Builtin`).

  A map-like custom type's TypeScript is generated from its `fields`
  (`AshTypescript.CustomTypes.Field`), so the entry has no `ts_type`.
  An entry without fields is for a field-bearing `Ash.Type.NewType` (an
  `Ash.TypedStruct`, or a NewType over `:map`, `:keyword`, `:tuple` or
  `:struct` with `fields`): it declares nothing and opts the type into an
  exported alias, whose fields come from the type.
  `zod` and `valibot` are optional escape hatches: a string, or an MFA called
  as `apply(m, f, [constraints | a])` that returns one.

  `ts_alias` is the exported TypeScript alias (default: the type's
  `typescript_type_alias/0`, else a built-in name (`Money` for
  `AshMoney.Types.Money`), else the joined module name,
  `SomeLib.Coordinates` → `SomeLibCoordinates`). The named zod / valibot schemas
  are the alias followed by the configured schema suffix; a replacement gets
  none.
  """

  alias AshTypescript.CustomTypes.{Field, Scalar}

  @type t :: %__MODULE__{
          module: module(),
          fields: [Field.t()],
          zod: Scalar.mapping(),
          valibot: Scalar.mapping(),
          ts_alias: String.t() | nil,
          __spark_metadata__: term()
        }

  defstruct [
    :module,
    :zod,
    :valibot,
    :ts_alias,
    fields: [],
    __spark_metadata__: nil
  ]
end
