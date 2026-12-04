# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Codegen.OptionalInputsAcceptUndefinedTest do
  # An optional input property accepts `undefined` (an omitted key on the
  # wire), so a Zod or Valibot schema's parsed output, whose optional keys
  # are `T | undefined`, is assignable under `exactOptionalPropertyTypes`.
  use ExUnit.Case

  alias AshTypescript.Test.CodegenTestHelper

  @moduletag :ash_typescript

  setup_all do
    {:ok, files} = CodegenTestHelper.generate_files()

    %{
      rpc: CodegenTestHelper.rpc_content(files),
      types: CodegenTestHelper.types_content(files),
      routes: CodegenTestHelper.routes_content(files)
    }
  end

  test "optional action inputs accept undefined", %{rpc: rpc} do
    input = type_block(rpc, "CreateTodoInput")

    assert input =~ "\n  description?: string | null | undefined;\n"
    assert input =~ "\n  title: string;\n"
  end

  test "optional fields of a typed-map input accept undefined", %{rpc: rpc} do
    input = type_block(rpc, "CreateTodoInput")

    assert input =~ "{viewCount?: number | null | undefined, "
    assert input =~ "{focusTimeSeconds: number, "
  end

  test "optional fields of an embedded resource input accept undefined", %{types: types} do
    input = type_block(types, "TodoMetadataInputSchema")

    assert input =~ "\n  subcategory?: string | null | undefined;\n"
    assert input =~ "\n  category: string;\n"
  end

  test "an optional non-nullable field with a default accepts undefined", %{types: types} do
    assert type_block(types, "TaskMetadataInputSchema") =~
             "\n  isPublic?: boolean | undefined;\n"
  end

  test "optional route input fields accept undefined", %{routes: routes} do
    input = type_block(routes, "DefaultsInput")

    assert input =~ "\n  pageSize?: number | undefined;\n"
    assert input =~ "\n  label?: string | null | undefined;\n"
    assert type_block(routes, "LoginInput") =~ "\n  code: string;\n"
  end

  test "optional route query fields accept undefined", %{routes: routes} do
    assert routes =~
             "export function searchPath(query: { q: string; " <>
               "page?: number | null | undefined; tags?: Array<string> | null | undefined }): string {"
  end

  defp type_block(content, name) do
    [_, rest] = String.split(content, "export type #{name} = {", parts: 2)
    [block | _] = String.split(rest, "\n};\n", parts: 2)
    block <> "\n"
  end
end
