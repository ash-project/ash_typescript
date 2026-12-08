# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.PageFalseCodegenTest do
  @moduledoc """
  `page: false` turns off pagination that isn't required, so the result is
  always a plain list. The generated config takes it only on list reads whose
  pagination is optional, and the generated function sends it as is. The
  result types are pinned in `test/ts/shouldPass/pageFalse.ts` and
  `test/ts/shouldFail/pageFalse.ts`.
  """
  use ExUnit.Case, async: false

  alias AshTypescript.Test.{CodegenTestHelper, TestHelpers}

  setup_all do
    {:ok, content} = CodegenTestHelper.generate_all_content()
    %{content: content}
  end

  defp config_type(content, name) do
    [_, rest] = String.split(content, "export type #{name}Config = {\n", parts: 2)
    rest |> String.split("\n};", parts: 2) |> hd()
  end

  defp function_body(content, name) do
    [_, rest] = String.split(content, "export async function #{name}<", parts: 2)
    rest |> String.split("\nexport ", parts: 2) |> hd()
  end

  test "an optional page with both kinds takes false", %{content: content} do
    assert config_type(content, "ListTodos") =~ ~r/\n  page\?: \(\n.*\n  \) \| false;/s
  end

  test "an optional keyset-only page takes false", %{content: content} do
    assert config_type(content, "ListRecentTodos") =~ ~r/\n  page\?: \{\n.*\n  \} \| false;/s
  end

  test "a required page doesn't take false", %{content: content} do
    body = function_body(content, "searchPaginatedTodos")
    refute body =~ "| false"
  end

  test "reads without pagination, get reads and mutations have no page", %{content: content} do
    for name <- ["listHighPriorityTodos", "getTodo", "createTodo"] do
      refute function_body(content, name) =~ "page", "#{name} has a page"
    end
  end

  test "the function sends false as is", %{content: content} do
    body = function_body(content, "listTodos")
    assert body =~ "...(config.page !== undefined && { page: config.page })"
  end

  # The runtime side of the generated types: false gives a plain list where
  # pagination is optional, `pagination_required` where it is required.
  test "ash_rpc returns a list for page false, and rejects it on a required page" do
    conn = TestHelpers.build_rpc_conn()

    assert %{"success" => true, "data" => data} =
             AshRpc.run_action(AshTypescript.RpcProfile, conn, %{
               "action" => "list_todos",
               "fields" => ["id"],
               "page" => false
             })

    assert is_list(data)

    assert %{"success" => false, "errors" => [%{"type" => "pagination_required"}]} =
             AshRpc.run_action(AshTypescript.RpcProfile, conn, %{
               "action" => "search_paginated_todos",
               "input" => %{"query" => "x"},
               "fields" => ["id"],
               "page" => false
             })
  end
end
