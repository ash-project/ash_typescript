# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.TypedMapEmbeddedRowsTest do
  @moduledoc """
  TypedMap fields whose type is an (array of) embedded resource are not
  string-selectable: they are excluded from `__primitiveFields`, so the
  generated TS types require nested field selection (which types the rows
  properly). The runtime stays lenient and still accepts a plain string,
  so pre-0.18 clients keep working against a 0.18 server (tested in ash_rpc).
  """
  use ExUnit.Case, async: false

  describe "generated types" do
    test "embedded-resource array field is excluded from __primitiveFields" do
      assert {:ok, content} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      # Embedded-resource array members emit the Relationship wrapper (not a
      # bare Array<X>) so ComplexFieldSelection/InferFieldValue can select
      # through them; nullability lives inside __resource.
      assert content =~
               "metadataReport: {rows: { __type: \"Relationship\"; __array: true; " <>
                 "__resource: TodoMetadataResourceSchema | null; }, " <>
                 "total: number, __type: \"TypedMap\", __primitiveFields: \"total\"}"
    end
  end
end
