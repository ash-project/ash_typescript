# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.GenericActionResultTypesTest do
  # The generated result types of generic actions. Their runtime is tested in
  # ash_rpc (generic_returns_test.exs, typed_struct_test.exs,
  # unconstrained_map_test.exs).
  use ExUnit.Case, async: false

  describe "get_custom_data_list action (array of unconstrained maps)" do
    test "generated result type is Array<Record<string, any>>" do
      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~
               "export type InferGetCustomDataListTodoResult = Array<Record<string, any>>;"
    end

    test "non-array unconstrained map result type remains Record<string, any>" do
      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~
               "export type InferGetCustomDataTodoResult = Record<string, any>;"
    end
  end

  describe "fields of a generic action with a field-selectable result" do
    test "are required" do
      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~
               ~r/export async function getSuggestion<Fields extends Readonly<GetSuggestionFields>>\(\n  config: \{\n(?:  .*\n)*?  fields: Fields;\n/
    end

    test "stay optional for a create action" do
      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~
               "export async function createArticleWithOptionalHeroImage<Fields extends " <>
                 "Readonly<CreateArticleWithOptionalHeroImageFields> | undefined = undefined>("
    end
  end

  describe "NewType wrapping map return type (get_suggestion)" do
    test "codegen generates fields type for NewType map return" do
      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ "GetSuggestionFields"
    end
  end

  describe "array of NewType wrapping map return type (list_suggestions)" do
    test "codegen generates fields type for array of NewType map return" do
      {:ok, typescript} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ "ListSuggestionsFields"
    end
  end
end
