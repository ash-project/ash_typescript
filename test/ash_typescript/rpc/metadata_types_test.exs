# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.MetadataTypesTest do
  # The generated metadata types. The runtime side of action metadata is tested
  # in ash_rpc (action_metadata_test.exs); show_metadata and metadata_field_names
  # reaching the entrypoint in rpc_mapping_source_test.exs.
  use ExUnit.Case

  # The runtime sends every exposed metadata field, a nilable unset one as
  # `null` (ash_rpc's action_metadata_test.exs), so the key is never optional.
  test "a nilable metadata field is a present key typed with | null" do
    {:ok, content} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

    assert content =~
             """
             export type CreateTaskMetadata = {
               someString: string;
               someNumber: number;
               someBoolean: boolean | null;
             };
             """
  end

  describe "resource, union and recursive metadata types" do
    test "resource and union metadata are plain data, and recursion stops at an untyped map" do
      {:ok, content} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      # A resource value is its public attributes; a union value one
      # `{member: value}` object per member; a recursive resource is expanded
      # once and its own type inside it is an untyped map.
      assert content =~
               """
               export type ReadTasksWithRichMetadataMetadata = {
                 assignee: {id: UUID, name: string | null} | null;
                 outcome: { done: boolean } | { reason: string } | null;
                 node: {id: UUID, label: string | null, parent: Record<string, any> | null} | null;
               };
               """
    end
  end
end
