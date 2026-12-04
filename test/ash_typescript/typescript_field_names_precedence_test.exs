# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.TypescriptFieldNamesPrecedenceTest do
  @moduledoc """
  A `typescript_field_names` mapping is the exact client-facing name of a field:
  it is used as-is under every output formatter, and the formatter only applies
  to fields without a mapping. Generated types and runtime values must agree.

  Fixtures: `AshTypescript.Test.TaskStats` maps `completed?` → "completed" and
  `is_urgent?` → "isUrgent" (other fields unmapped); `AshTypescript.Test.CustomMetadata`
  maps every field (`is_active?` → "isActive", ...); `AshTypescript.Test.InputParsing.Stats`
  maps `total_count_1` and `is_complete?` but not `last_updated_at`.
  """
  use ExUnit.Case, async: true

  alias AshTypescript.Test.CodegenTestHelper
  alias AshTypescript.Test.TestHelpers

  @moduletag :ash_typescript

  setup_all do
    base = AshTypescript.manifest()

    %{
      manifests: %{
        pascal_case:
          AshTypescript.Manifest.redecorate(base,
            output_formatter: :pascal_case
          ),
        snake_case:
          AshTypescript.Manifest.redecorate(base,
            output_formatter: :snake_case
          )
      }
    }
  end

  for {formatter, total_count, last_updated_at} <- [
        {:pascal_case, "TotalCount", "LastUpdatedAt"},
        {:snake_case, "total_count", "last_updated_at"}
      ] do
    describe "with output_field_formatter #{inspect(formatter)}" do
      setup %{manifests: manifests} do
        manifest = Map.fetch!(manifests, unquote(formatter))
        {:ok, files} = CodegenTestHelper.generate_files(:ash_typescript, manifest: manifest)
        %{files: files, manifest: manifest}
      end

      test "typed map types use mappings as-is and format only unmapped fields", %{files: files} do
        types = CodegenTestHelper.types_content(files)

        # TaskStats (output, with field-selection metadata): mapped fields as-is,
        # the unmapped `total_count` formatted
        assert types =~
                 "{#{unquote(total_count)}: number | null, completed: boolean | null, " <>
                   "isUrgent: boolean | null, "

        assert types =~ ~s["#{unquote(total_count)}" | "completed" | "isUrgent"]

        # CustomMetadata maps every field
        assert types =~
                 "{field1: string, isActive: boolean, line2: string | null, __type: \"TypedMap\", " <>
                   ~s[__primitiveFields: "field1" | "isActive" | "line2"}]
      end

      test "typed map input types use mappings as-is", %{files: files} do
        types = CodegenTestHelper.types_content(files)

        assert types =~
                 "{totalCount1: number, isComplete?: boolean | null | undefined, " <>
                   "#{unquote(last_updated_at)}?: UtcDateTime | null | undefined}"
      end

      test "validation schemas use mappings as-is", %{files: files} do
        for content <- [
              CodegenTestHelper.zod_content(files),
              CodegenTestHelper.valibot_content(files)
            ] do
          # InputParsing.Stats maps `total_count_1` and `is_complete?`; its
          # `last_updated_at` is unmapped and gets formatted
          assert content =~ "totalCount1:"
          assert content =~ "isComplete:"
          assert content =~ "#{unquote(last_updated_at)}:"
          refute content =~ ~r/\bTotalCount1:|\btotal_count_1:|\bIsComplete:|\bis_complete:/
        end
      end

      test "metadata names equal the runtime's client metadata names", %{
        files: files,
        manifest: manifest
      } do
        rpc = CodegenTestHelper.rpc_content(files)

        metadata =
          rpc
          |> String.split("export type ReadTasksWithMappedMetadataMetadata = {", parts: 2)
          |> List.last()
          |> String.split("};", parts: 2)
          |> hd()

        wire = AshRpc.Manifest.entrypoint_lookup(manifest)["read_tasks_with_mapped_metadata"]
        clients = Map.keys(wire.client_metadata_field_names)
        assert Enum.sort(clients) == ["field2", "isValid", "meta1"]

        for client <- clients, do: assert(metadata =~ ~r/\b#{client}\??: /)

        refute metadata =~ ~r/\b(Meta1|IsValid|Field2|meta_1|is_valid|field_2)\??: /
      end

      test "typed controller result types use mappings as-is", %{files: files} do
        routes = CodegenTestHelper.routes_content(files)

        assert routes =~
                 "export type UpdateProviderResult = {field1: string, isActive: boolean, line2: string | null};"
      end

      test "RPC parses nested input keys named as the generated input type", %{
        manifest: manifest
      } do
        fmt = &AshTypescript.FieldFormatter.format_field_name(&1, unquote(formatter))

        # Top-level request keys are formatter names too
        params = %{
          fmt.(:action) => "create_input_parsing",
          fmt.(:input) => %{
            fmt.(:user_name) => "user",
            fmt.(:email_address) => "user@example.com",
            fmt.(:stats) => %{
              "totalCount1" => 5,
              "isComplete" => true,
              unquote(last_updated_at) => "2024-01-01T00:00:00Z"
            }
          },
          fmt.(:fields) => [
            %{fmt.(:stats) => ["totalCount1", "isComplete", unquote(last_updated_at)]}
          ]
        }

        result =
          AshRpc.run_action(AshTypescript.RpcProfile, TestHelpers.build_rpc_conn(), params,
            manifest: manifest
          )

        assert %{"totalCount1" => 5, "isComplete" => true} =
                 stats = result |> Map.fetch!(fmt.(:data)) |> Map.fetch!(fmt.(:stats))

        assert stats[unquote(last_updated_at)]
      end

      test "RPC accepts and returns the generated names", %{manifest: manifest} do
        fmt = &AshTypescript.FieldFormatter.format_field_name(&1, unquote(formatter))

        params = %{
          fmt.(:action) => "get_task_stats",
          fmt.(:input) => %{fmt.(:task_id) => Ash.UUID.generate()},
          fmt.(:fields) => [unquote(total_count), "completed", "isUrgent"]
        }

        result =
          AshRpc.run_action(AshTypescript.RpcProfile, TestHelpers.build_rpc_conn(), params,
            manifest: manifest
          )

        data_key = AshTypescript.FieldFormatter.format_field_name(:data, unquote(formatter))

        assert %{^data_key => data} = result
        assert data == %{unquote(total_count) => 10, "completed" => true, "isUrgent" => false}
      end
    end
  end
end
