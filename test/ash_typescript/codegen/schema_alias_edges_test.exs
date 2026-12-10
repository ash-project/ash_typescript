# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Codegen.SchemaAliasEdgesTest do
  @moduledoc """
  Schema aliases of types used only at a plain position (action metadata),
  over an inline manifest:

    * an aliased type whose fields reach a non-embedded resource gets no
      schema alias: the resource's `XResourceSchema` exists only for RPC,
      embedded and struct-argument resources, and such a type can reach one
      that has none. Its plain alias is generated; any result positions stay
      inline. Embedded resources always have theirs;
    * an array of an aliased type in another's fields references the item's
      schema alias, `X & { __array: true }`.
  """
  use ExUnit.Case, async: false

  alias AshTypescript.Test.{CodegenTestHelper, InlineManifest}

  defmodule Target do
    use Ash.Resource,
      domain: AshTypescript.Codegen.SchemaAliasEdgesTest.Domain,
      data_layer: Ash.DataLayer.Ets,
      extensions: [AshTypescript.Resource]

    typescript do
      type_name "SchemaAliasTarget"
    end

    attributes do
      uuid_primary_key :id
      attribute :name, :string, public?: true
    end

    actions do
      defaults [:read]
    end
  end

  defmodule Note do
    use Ash.Resource, data_layer: :embedded, domain: nil, extensions: [AshTypescript.Resource]

    typescript do
      type_name "SchemaAliasNote"
    end

    attributes do
      attribute :body, :string, public?: true
    end
  end

  defmodule RefMap do
    use Ash.Type.NewType,
      subtype_of: :map,
      constraints: [
        fields: [
          target: [type: :struct, constraints: [instance_of: Target]],
          label: [type: :string]
        ]
      ]

    def typescript_type_alias, do: "SchemaAliasRefMap"
  end

  defmodule NoteMap do
    use Ash.Type.NewType,
      subtype_of: :map,
      constraints: [
        fields: [
          note: [type: Note],
          label: [type: :string]
        ]
      ]

    def typescript_type_alias, do: "SchemaAliasNoteMap"
  end

  defmodule Basket do
    use Ash.Type.NewType,
      subtype_of: :map,
      constraints: [
        fields: [
          prices: [type: {:array, AshMoney.Types.Money}],
          label: [type: :string]
        ]
      ]

    def typescript_type_alias, do: "SchemaAliasBasket"
  end

  defmodule Holder do
    use Ash.Resource,
      domain: AshTypescript.Codegen.SchemaAliasEdgesTest.Domain,
      data_layer: Ash.DataLayer.Ets,
      extensions: [AshTypescript.Resource]

    typescript do
      type_name "SchemaAliasHolder"
    end

    attributes do
      uuid_primary_key :id
      attribute :title, :string, public?: true
    end

    actions do
      read :read do
        primary? true
        metadata :ref, RefMap
        metadata :note, NoteMap
        metadata :basket, Basket
      end
    end
  end

  defmodule Domain do
    use Ash.Domain, extensions: [AshTypescript.Rpc], validate_config_inclusion?: false

    typescript_rpc do
      resource Holder do
        rpc_action :list_schema_alias_holders, :read, show_metadata: [:ref, :note, :basket]
      end
    end

    resources do
      resource Holder
      resource Target
    end
  end

  setup_all do
    manifest = InlineManifest.build!(domains: [Domain])
    {:ok, files} = CodegenTestHelper.generate_files(:ash_typescript, manifest: manifest)
    %{types: CodegenTestHelper.types_content(files)}
  end

  test "a type reaching a non-embedded resource gets its plain alias and no schema alias", %{
    types: types
  } do
    assert types =~ ~r/^export type SchemaAliasRefMap = /m
    refute types =~ "SchemaAliasRefMapTypedMapSchema"
  end

  test "a type reaching only an embedded resource keeps its schema alias", %{types: types} do
    assert types =~
             ~s(export type SchemaAliasNoteMapTypedMapSchema = {note: { __type: "Relationship"; __resource: SchemaAliasNoteResourceSchema | null; }, label: string | null, __type: "TypedMap", __primitiveFields: "label"};)
  end

  test "an array of an aliased type references the item's schema alias", %{types: types} do
    assert types =~
             ~s(export type SchemaAliasBasketTypedMapSchema = {prices: MoneyTypedMapSchema & { __array: true } | null, label: string | null, __type: "TypedMap", __primitiveFields: "label"};)
  end

  test "every resource schema a schema alias names is generated", %{types: types} do
    referenced =
      ~r/\b(\w+ResourceSchema)\b/
      |> Regex.scan(types, capture: :all_but_first)
      |> List.flatten()
      |> Enum.uniq()

    missing = Enum.reject(referenced, &(types =~ ~r/^export type #{&1}\b/m))
    assert missing == []
  end
end
