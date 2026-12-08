# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Codegen.NilItemsTest.Shelf do
  @moduledoc false
  use Ash.Resource,
    domain: AshTypescript.Codegen.NilItemsTest.Domain,
    data_layer: Ash.DataLayer.Ets,
    extensions: [AshTypescript.Resource]

  typescript do
    type_name "NiShelf"
  end

  ets do
    private? true
  end

  attributes do
    uuid_primary_key :id
    attribute :tags, {:array, :string}, public?: true, constraints: [nil_items?: true]
    attribute :codes, {:array, :string}, public?: true, constraints: [remove_nil_items?: true]
    attribute :names, {:array, :string}, public?: true
  end

  actions do
    defaults [:read]

    create :create do
      accept [:tags, :codes, :names]
    end
  end
end

defmodule AshTypescript.Codegen.NilItemsTest.Domain do
  @moduledoc false
  use Ash.Domain, otp_app: :ash_typescript, extensions: [AshTypescript.Rpc]

  typescript_rpc do
    resource AshTypescript.Codegen.NilItemsTest.Shelf do
      rpc_action :ni_create_shelf, :create
      rpc_action :ni_list_shelves, :read
    end
  end

  resources do
    resource AshTypescript.Codegen.NilItemsTest.Shelf
  end
end

defmodule AshTypescript.Codegen.NilItemsTest do
  @moduledoc """
  An array with `nil_items?: true` takes and returns `null` items, so its input
  and output types are `Array<T | null>` and its item schemas nullable. One with
  `remove_nil_items?: true` takes `null` items (the server drops them) and never
  returns them: `Array<T | null>` and nullable item schemas on input only.
  """
  use ExUnit.Case, async: false

  alias AshTypescript.Codegen.NilItemsTest.{Domain, Shelf}
  alias AshTypescript.Test.{CodegenTestHelper, InlineManifest}

  @otp_app :ash_typescript_nil_items_test

  setup_all do
    manifest = InlineManifest.build!(otp_app: @otp_app, domains: [Domain], body: nil)
    {:ok, files} = CodegenTestHelper.generate_files(@otp_app, manifest: manifest)
    %{files: files}
  end

  defp file(files, suffix) do
    Enum.find_value(files, fn {path, content} ->
      if String.ends_with?(path, suffix), do: content
    end)
  end

  defp block(content, opening) do
    [_, rest] = String.split(content, opening, parts: 2)
    [body | _] = String.split(rest, ~r/\n\}\)?;?\n/, parts: 2)
    body
  end

  test "Ash takes null items where the types say so" do
    input = %{tags: ["a", nil], codes: ["a", nil], names: ["a"]}
    shelf = Shelf |> Ash.Changeset.for_create(:create, input) |> Ash.create!()

    assert shelf.tags == ["a", nil]
    assert shelf.codes == ["a"]

    assert {:error, _} =
             Shelf |> Ash.Changeset.for_create(:create, %{names: ["a", nil]}) |> Ash.create()
  end

  test "input types", %{files: files} do
    input = block(file(files, "generated.ts"), "export type NiCreateShelfInput = {")

    assert input =~ "  tags?: Array<string | null> | null | undefined;"
    assert input =~ "  codes?: Array<string | null> | null | undefined;"
    assert input =~ "  names?: Array<string> | null | undefined;"
  end

  test "output types", %{files: files} do
    schema = block(file(files, "ash_types.ts"), "export type NiShelfResourceSchema = {")

    assert schema =~ "  tags: Array<string | null> | null;"
    assert schema =~ "  codes: Array<string> | null;"
    assert schema =~ "  names: Array<string> | null;"
  end

  test "zod", %{files: files} do
    schema = block(file(files, "ash_zod.ts"), "export const niCreateShelfZodSchema = z.object({")

    assert schema =~ "  tags: z.array(z.string().min(1).nullable()).nullable().optional(),"
    assert schema =~ "  codes: z.array(z.string().min(1).nullable()).nullable().optional(),"
    assert schema =~ "  names: z.array(z.string().min(1)).nullable().optional(),"
  end

  test "valibot", %{files: files} do
    schema =
      block(file(files, "ash_valibot.ts"), "export const niCreateShelfValibotSchema = v.object({")

    assert schema =~
             "  tags: v.optional(v.nullable(v.array(v.nullable(v.pipe(v.string(), v.minLength(1)))))),"

    assert schema =~
             "  codes: v.optional(v.nullable(v.array(v.nullable(v.pipe(v.string(), v.minLength(1)))))),"

    assert schema =~
             "  names: v.optional(v.nullable(v.array(v.pipe(v.string(), v.minLength(1))))),"
  end
end
