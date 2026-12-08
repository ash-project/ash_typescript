# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Codegen.SortFieldsRuleTest do
  @moduledoc """
  `<resource>SortFields` lists the fields the runtime accepts in `sort`
  (`AshRpc.Introspection.sortable_field?/3`): a calculation with a required
  argument is left out, since a sort string can't pass the argument. The
  resource lives in an inline manifest so the committed `test/ts` output
  stays as it is.
  """
  use ExUnit.Case, async: true

  alias AshTypescript.Codegen.SortTypes
  alias AshTypescript.Test.InlineManifest

  defmodule Item do
    @moduledoc false
    use Ash.Resource,
      domain: AshTypescript.Codegen.SortFieldsRuleTest.Domain,
      data_layer: Ash.DataLayer.Ets,
      extensions: [AshTypescript.Resource]

    typescript do
      type_name "SortRuleItem"
    end

    ets do
      private? true
    end

    attributes do
      uuid_primary_key :id
      attribute :title, :string, public?: true
    end

    aggregates do
      count :self_count, :siblings, public?: true
    end

    relationships do
      has_many :siblings, __MODULE__, public?: true, destination_attribute: :id
    end

    calculations do
      calculate :plain_label, :string, expr("x"), public?: true

      calculate :optional_label, :string, expr("x") do
        public? true
        argument :prefix, :string
      end

      calculate :required_label, :string, expr("x") do
        public? true
        argument :prefix, :string, allow_nil?: false
      end
    end

    actions do
      defaults [:read]
    end
  end

  defmodule Domain do
    @moduledoc false
    use Ash.Domain,
      otp_app: :ash_typescript,
      extensions: [AshTypescript.Rpc],
      validate_config_inclusion?: false

    typescript_rpc do
      resource AshTypescript.Codegen.SortFieldsRuleTest.Item do
        rpc_action :list_sort_rule_items, :read
      end
    end

    resources do
      resource AshTypescript.Codegen.SortFieldsRuleTest.Item
    end
  end

  setup_all do
    manifest = InlineManifest.build!(domains: [Domain])
    %{sort_type: SortTypes.generate_sort_type(Item, AshRpc.Manifest.resource_lookup(manifest))}
  end

  test "lists attributes, aggregates and calculations without required arguments, in order",
       %{sort_type: sort_type} do
    assert sort_type =~
             ~s(export const sortRuleItemSortFields = ["id", "optionalLabel", "plainLabel", "selfCount", "title"] as const;)
  end

  test "leaves out a calculation with a required argument", %{sort_type: sort_type} do
    refute sort_type =~ "requiredLabel"
  end
end
