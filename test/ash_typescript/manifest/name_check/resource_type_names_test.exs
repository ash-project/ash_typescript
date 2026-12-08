# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Manifest.NameCheck.ResourceTypeNamesTest do
  # A resource's `type_name` end to end: every exported name of the resource
  # is built from it (`XResourceSchema`, `xFilterFields`, …), so one that
  # isn't a TypeScript identifier fails the manifest compile with the name
  # check's report.
  use ExUnit.Case, async: true

  alias AshTypescript.Manifest.NameCheck.ResourceTypeNamesTest, as: T
  alias AshTypescript.Test.InlineManifest

  defmodule DashRes do
    @moduledoc false
    use Ash.Resource,
      domain: nil,
      data_layer: Ash.DataLayer.Ets,
      extensions: [AshTypescript.Resource]

    typescript do
      type_name "Todo-Item"
    end

    attributes do
      uuid_primary_key :id
    end

    actions do
      defaults [:read]
    end
  end

  defmodule ReservedRes do
    @moduledoc false
    use Ash.Resource,
      domain: nil,
      data_layer: Ash.DataLayer.Ets,
      extensions: [AshTypescript.Resource]

    # Never emitted bare: `classResourceSchema`, `classFilterFields`, … are
    # valid names.
    typescript do
      type_name "class"
    end

    attributes do
      uuid_primary_key :id
    end

    actions do
      defaults [:read]
    end
  end

  defmodule DashEmbedded do
    @moduledoc false
    use Ash.Resource, data_layer: :embedded, extensions: [AshTypescript.Resource]

    typescript do
      type_name "Bad-Embedded"
    end

    attributes do
      attribute :label, :string, public?: true
    end
  end

  defmodule HolderRes do
    @moduledoc false
    use Ash.Resource,
      domain: nil,
      data_layer: Ash.DataLayer.Ets,
      extensions: [AshTypescript.Resource]

    typescript do
      type_name "TypeNameHolder"
    end

    attributes do
      uuid_primary_key :id

      attribute :part, AshTypescript.Manifest.NameCheck.ResourceTypeNamesTest.DashEmbedded,
        public?: true
    end

    actions do
      defaults [:read]
    end
  end

  defmodule EmbeddedDomain do
    @moduledoc false
    use Ash.Domain, otp_app: :ash_typescript, extensions: [AshTypescript.Rpc]

    typescript_rpc do
      resource AshTypescript.Manifest.NameCheck.ResourceTypeNamesTest.HolderRes do
        rpc_action :list_type_name_holders, :read
      end
    end

    resources do
      resource AshTypescript.Manifest.NameCheck.ResourceTypeNamesTest.HolderRes
    end
  end

  defmodule DashDomain do
    @moduledoc false
    use Ash.Domain, otp_app: :ash_typescript, extensions: [AshTypescript.Rpc]

    typescript_rpc do
      resource AshTypescript.Manifest.NameCheck.ResourceTypeNamesTest.DashRes do
        rpc_action :list_type_name_dash_items, :read
      end
    end

    resources do
      resource AshTypescript.Manifest.NameCheck.ResourceTypeNamesTest.DashRes
    end
  end

  defmodule ReservedDomain do
    @moduledoc false
    use Ash.Domain, otp_app: :ash_typescript, extensions: [AshTypescript.Rpc]

    typescript_rpc do
      resource AshTypescript.Manifest.NameCheck.ResourceTypeNamesTest.ReservedRes do
        rpc_action :list_type_name_reserved_items, :read
      end
    end

    resources do
      resource AshTypescript.Manifest.NameCheck.ResourceTypeNamesTest.ReservedRes
    end
  end

  test "a type_name that isn't an identifier fails the manifest compile" do
    error = assert_raise RuntimeError, fn -> InlineManifest.build!(domains: [T.DashDomain]) end

    assert error.message =~ "Invalid generated names found."

    assert error.message =~
             ~s[  #{inspect(T.DashRes)}:\n] <>
               ~s[    - The type_name "Todo-Item" of #{inspect(T.DashRes)} is not a TypeScript ] <>
               "identifier: set another type_name in its typescript block.\n"
  end

  test "an embedded resource's type_name that isn't an identifier fails the manifest compile" do
    error =
      assert_raise RuntimeError, fn -> InlineManifest.build!(domains: [T.EmbeddedDomain]) end

    assert error.message =~
             ~s[  #{inspect(T.DashEmbedded)}:\n] <>
               ~s[    - The type_name "Bad-Embedded" of #{inspect(T.DashEmbedded)} is not a TypeScript ] <>
               "identifier: set another type_name in its typescript block.\n"
  end

  test "a type_name that is a reserved word compiles" do
    assert %Ash.Info.Manifest{} = InlineManifest.build!(domains: [T.ReservedDomain])
  end
end
