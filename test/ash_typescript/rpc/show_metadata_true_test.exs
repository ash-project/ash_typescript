# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.ShowMetadataTrueTest do
  @moduledoc """
  `show_metadata: true` exposes every metadata field, like `nil`, on the
  entrypoint and in the generated types. The domain lives in an inline
  manifest so the committed `test/ts` output stays as it is.
  """
  use ExUnit.Case, async: false

  alias AshTypescript.Rpc.Codegen.TypeGenerators.MetadataTypes
  alias AshTypescript.Test.InlineManifest

  defmodule Item do
    @moduledoc false
    use Ash.Resource,
      domain: AshTypescript.Rpc.ShowMetadataTrueTest.Domain,
      data_layer: Ash.DataLayer.Ets,
      extensions: [AshTypescript.Resource]

    typescript do
      type_name "ShowMetadataItem"
    end

    ets do
      private? true
    end

    attributes do
      uuid_primary_key :id
    end

    actions do
      defaults [:read]

      read :read_with_metadata do
        metadata :some_string, :string, allow_nil?: false
        metadata :some_number, :integer
      end
    end
  end

  defmodule Domain do
    @moduledoc false
    use Ash.Domain,
      otp_app: :ash_typescript,
      extensions: [AshTypescript.Rpc],
      validate_config_inclusion?: false

    typescript_rpc do
      resource AshTypescript.Rpc.ShowMetadataTrueTest.Item do
        rpc_action :list_items_metadata_true, :read_with_metadata, show_metadata: true
        rpc_action :list_items_metadata_nil, :read_with_metadata, show_metadata: nil
      end
    end

    resources do
      resource AshTypescript.Rpc.ShowMetadataTrueTest.Item
    end
  end

  setup_all do
    %{manifest: InlineManifest.build!(domains: [Domain])}
  end

  test "true exposes every metadata field on the entrypoint, like nil", %{manifest: m} do
    entrypoints = AshRpc.Manifest.entrypoint_lookup(m)

    assert entrypoints["list_items_metadata_true"].exposed_metadata_fields ==
             [:some_string, :some_number]

    assert entrypoints["list_items_metadata_nil"].exposed_metadata_fields ==
             [:some_string, :some_number]
  end

  test "true generates the same metadata type as nil", %{manifest: m} do
    for {name, type_name} <- [
          {:list_items_metadata_true, "ListItemsMetadataTrue"},
          {:list_items_metadata_nil, "ListItemsMetadataNil"}
        ] do
      entrypoint =
        Enum.find(m.entrypoints, &(&1.config.ash_typescript.rpc_action.name == name))

      rpc_action = entrypoint.config.ash_typescript.rpc_action

      type =
        AshTypescript.with_manifest(m, fn ->
          MetadataTypes.generate_action_metadata_type(entrypoint.action, rpc_action, name)
        end)

      assert type ==
               """

               export type #{type_name}Metadata = {
                 someString: string;
                 someNumber: number | null;
               };
               """
    end
  end
end
