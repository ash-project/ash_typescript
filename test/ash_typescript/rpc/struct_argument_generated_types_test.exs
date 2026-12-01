# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.StructArgumentGeneratedTypesTest do
  @moduledoc """
  Generated input types for action arguments with resource struct types.
  """
  use ExUnit.Case, async: false

  # Snapshot the global config this module mutates so it cannot leak into
  # later test modules.
  setup_all do
    AshTypescript.Test.TestHelpers.restore_application_env_on_exit([:enable_namespace_files])
  end

  setup do
    Application.put_env(:ash_typescript, :enable_namespace_files, false)
    :ok
  end

  describe "TypeScript type generation for struct arguments" do
    test "generates correct input type for assign_to_user action" do
      {:ok, typescript} =
        AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ "assignee: UserInputSchema"
      refute typescript =~ "assignee: UserResourceSchema"
    end

    test "generates correct input type for assign_to_users action with array" do
      {:ok, typescript} =
        AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ "assignees: Array<UserInputSchema>"
      refute typescript =~ "assignees: Array<UserResourceSchema>"
    end

    test "UserInputSchema does not include metadata fields" do
      {:ok, typescript} =
        AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ "export type UserInputSchema = {"

      lines = String.split(typescript, "\n")

      in_user_input_schema =
        Enum.reduce_while(lines, false, fn line, in_schema ->
          cond do
            String.contains?(line, "export type UserInputSchema = {") -> {:cont, true}
            in_schema and String.contains?(line, "__type") -> {:halt, :found_metadata}
            in_schema and String.contains?(line, "};") -> {:halt, :no_metadata}
            true -> {:cont, in_schema}
          end
        end)

      assert in_user_input_schema == :no_metadata,
             "UserInputSchema should not contain __type metadata"
    end
  end
end
