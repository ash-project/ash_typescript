# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.RpcGetActionsTest do
  @moduledoc """
  Tests for get? and get_by RPC action options.
  """
  use ExUnit.Case, async: false

  # Snapshot the global config this module mutates so it cannot leak into
  # later test modules.
  setup_all do
    AshTypescript.Test.TestHelpers.restore_application_env_on_exit([
      :enable_namespace_files,
      :not_found_error?
    ])
  end

  alias AshTypescript.Test.TestHelpers

  setup do
    Application.put_env(:ash_typescript, :enable_namespace_files, false)
    :ok
  end

  describe "get actions - type generation verification" do
    setup do
      {:ok, generated} = AshTypescript.Test.CodegenTestHelper.generate_all_content()
      {:ok, generated: generated}
    end

    test "get_single_todo has correct function signature in generated code", %{
      generated: generated
    } do
      assert String.contains?(generated, "export async function getSingleTodo")
      assert String.contains?(generated, "GetSingleTodoInput")
      assert String.contains?(generated, "input?: GetSingleTodoInput")
    end

    test "get_user_by_email has correct function signature with getBy in generated code", %{
      generated: generated
    } do
      assert String.contains?(generated, "export async function getUserByEmail")
      assert String.contains?(generated, "getBy: {")
      assert String.contains?(generated, "email: string")
    end

    test "get_todo_by_user_and_status has correct function signature with multiple getBy fields",
         %{
           generated: generated
         } do
      assert String.contains?(generated, "export async function getTodoByUserAndStatus")
      assert String.contains?(generated, "getBy: {")
      assert String.contains?(generated, "userId: UUID")

      assert String.contains?(
               generated,
               "status: \"cancelled\" | \"finished\" | \"ongoing\" | \"pending\""
             )
    end

    test "get actions do not have pagination or filter options", %{generated: generated} do
      [_, after_get_single] =
        String.split(generated, "export async function getSingleTodo", parts: 2)

      get_single_block = String.split(after_get_single, "export async function", parts: 2) |> hd()

      refute String.contains?(get_single_block, "page?:")
      refute String.contains?(get_single_block, "filter?:")

      [_, after_get_by_email] =
        String.split(generated, "export async function getUserByEmail", parts: 2)

      get_by_email_block =
        String.split(after_get_by_email, "export async function", parts: 2) |> hd()

      refute String.contains?(get_by_email_block, "page?:")
      refute String.contains?(get_by_email_block, "filter?:")
    end
  end

  describe "not_found_error? global config" do
    setup do
      # Restore per test, not just per module: later tests in this file rely on
      # the default (unset) behaviour.
      TestHelpers.restore_application_env_on_exit([:not_found_error?])

      %{conn: TestHelpers.build_rpc_conn()}
    end

    test "global config false makes default behavior return null", %{conn: conn} do
      Application.put_env(:ash_typescript, :not_found_error?, false)

      # not_found_error? is resolved when the manifest is decorated.
      manifest = AshTypescript.Manifest.redecorate(AshTypescript.manifest(), [])

      result =
        AshRpc.run_action(
          AshTypescript.RpcProfile,
          conn,
          %{
            "action" => "get_user_by_email",
            "getBy" => %{
              "email" => "nonexistent_global_false@example.com"
            },
            "fields" => ["id", "name"]
          },
          manifest: manifest
        )

      assert result["success"] == true
      assert result["data"] == nil
    end

    test "explicit action config overrides global config false", %{conn: conn} do
      Application.put_env(:ash_typescript, :not_found_error?, false)

      # not_found_error? is resolved when the manifest is decorated.
      manifest = AshTypescript.Manifest.redecorate(AshTypescript.manifest(), [])

      result =
        AshRpc.run_action(
          AshTypescript.RpcProfile,
          conn,
          %{
            "action" => "get_user_by_email_error",
            "getBy" => %{
              "email" => "nonexistent_override@example.com"
            },
            "fields" => ["id", "name"]
          },
          manifest: manifest
        )

      assert result["success"] == false
      assert is_list(result["errors"])
      [error | _] = result["errors"]
      assert error["type"] == "not_found" or error["type"] == "NotFound"
    end

    test "explicit action config false overrides global config true", %{conn: conn} do
      Application.put_env(:ash_typescript, :not_found_error?, true)

      # not_found_error? is resolved when the manifest is decorated.
      manifest = AshTypescript.Manifest.redecorate(AshTypescript.manifest(), [])

      result =
        AshRpc.run_action(
          AshTypescript.RpcProfile,
          conn,
          %{
            "action" => "get_user_by_email_nullable",
            "getBy" => %{
              "email" => "nonexistent_override_false@example.com"
            },
            "fields" => ["id", "name"]
          },
          manifest: manifest
        )

      assert result["success"] == true
      assert result["data"] == nil
    end
  end

  describe "not_found_error? TypeScript codegen" do
    setup do
      {:ok, generated} = AshTypescript.Test.CodegenTestHelper.generate_all_content()
      {:ok, generated: generated}
    end

    test "result type includes | null for not_found_error?: false actions", %{
      generated: generated
    } do
      assert String.contains?(generated, "InferGetUserByEmailNullableResult<")

      [_, after_nullable_result] =
        String.split(generated, "InferGetUserByEmailNullableResult<", parts: 2)

      result_type_block =
        String.split(after_nullable_result, "export type", parts: 2)
        |> hd()

      assert String.contains?(result_type_block, "| null")
    end

    test "result type does not include | null for default not_found_error? (true)", %{
      generated: generated
    } do
      assert String.contains?(generated, "InferGetUserByEmailResult<")

      [_, after_result] =
        String.split(generated, "export type InferGetUserByEmailResult<", parts: 2)

      result_type_line =
        after_result
        |> String.split(";", parts: 2)
        |> hd()

      refute String.contains?(result_type_line, "| null")
    end

    test "result type does not include | null for explicit not_found_error?: true", %{
      generated: generated
    } do
      assert String.contains?(generated, "InferGetUserByEmailErrorResult<")

      [_, after_error_result] =
        String.split(generated, "export type InferGetUserByEmailErrorResult<", parts: 2)

      result_type_line =
        after_error_result
        |> String.split(";", parts: 2)
        |> hd()

      refute String.contains?(result_type_line, "| null")
    end
  end
end
