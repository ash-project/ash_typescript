# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Manifest.VerifyUniqueTypeNamesTest.Fixtures do
  @moduledoc false

  defmodule Order do
    @moduledoc false
    use Ash.Resource,
      domain: nil,
      data_layer: Ash.DataLayer.Ets,
      extensions: [AshTypescript.Resource]

    typescript do
      type_name "Purchase"
    end

    attributes do
      uuid_primary_key :id
    end

    actions do
      defaults [:read]
    end
  end

  defmodule Invoice do
    @moduledoc false
    use Ash.Resource,
      domain: nil,
      data_layer: Ash.DataLayer.Ets,
      extensions: [AshTypescript.Resource]

    typescript do
      type_name "Purchase"
    end

    attributes do
      uuid_primary_key :id
    end

    actions do
      defaults [:read]
    end
  end

  defmodule Receipt do
    @moduledoc false
    use Ash.Resource,
      domain: nil,
      data_layer: Ash.DataLayer.Ets,
      extensions: [AshTypescript.Resource]

    typescript do
      type_name "Receipt"
    end

    attributes do
      uuid_primary_key :id
    end

    actions do
      defaults [:read]
    end
  end

  defmodule PurchaseLine do
    @moduledoc false
    use Ash.Resource, data_layer: :embedded, extensions: [AshTypescript.Resource]

    typescript do
      type_name "Receipt"
    end

    attributes do
      attribute :label, :string, public?: true
    end
  end

  defmodule Basket do
    @moduledoc false
    use Ash.Resource,
      domain: nil,
      data_layer: Ash.DataLayer.Ets,
      extensions: [AshTypescript.Resource]

    typescript do
      type_name "Basket"
    end

    attributes do
      uuid_primary_key :id
      attribute :line, PurchaseLine, public?: true
    end

    actions do
      defaults [:read]
    end
  end

  defmodule EmbeddedDuplicateDomain do
    @moduledoc false
    use Ash.Domain, extensions: [AshTypescript.Rpc], validate_config_inclusion?: false

    typescript_rpc do
      resource Basket do
        rpc_action :list_baskets, :read
      end

      resource Receipt do
        rpc_action :list_receipts, :read
      end
    end

    resources do
      resource Basket
      resource Receipt
    end
  end

  defmodule DuplicateDomain do
    @moduledoc false
    use Ash.Domain, extensions: [AshTypescript.Rpc], validate_config_inclusion?: false

    typescript_rpc do
      resource Order do
        rpc_action :list_orders, :read
      end

      resource Invoice do
        rpc_action :list_invoices, :read
      end
    end

    resources do
      resource Order
      resource Invoice
    end
  end

  defmodule UniqueDomain do
    @moduledoc false
    use Ash.Domain, extensions: [AshTypescript.Rpc], validate_config_inclusion?: false

    typescript_rpc do
      resource Order do
        rpc_action :list_orders, :read
      end

      resource Receipt do
        rpc_action :list_receipts, :read
      end
    end

    resources do
      resource Order
      resource Receipt
    end
  end
end

defmodule AshTypescript.Manifest.VerifyUniqueTypeNamesTest do
  @moduledoc """
  Every resource in the manifest has its own TypeScript type name: codegen
  derives every exported resource name from it. The check runs when the
  manifest compiles, over the manifest's resources, whatever the otp_app's
  domains are.
  """
  use ExUnit.Case, async: false

  alias AshTypescript.Manifest.VerifyUniqueTypeNamesTest.Fixtures

  test "two resources of the manifest with one type_name fail the manifest" do
    assert {:error, message} = silent_verify_for_domains([Fixtures.DuplicateDomain])

    assert message == """
           Verifier: AshTypescript.Manifest.Verifiers.VerifyUniqueTypeNames
           Error: Duplicate TypeScript type names found:
           Type name "Purchase" is used by: #{inspect(Fixtures.Invoice)}, #{inspect(Fixtures.Order)}

           Each resource in the manifest needs its own type name: set another `type_name` \
           in the `typescript` block of all but one of them.\
           """
  end

  test "an embedded resource with another resource's type_name fails the manifest" do
    assert {:error, message} = silent_verify_for_domains([Fixtures.EmbeddedDuplicateDomain])

    assert message =~
             ~s[Type name "Receipt" is used by: #{inspect(Fixtures.PurchaseLine)}, #{inspect(Fixtures.Receipt)}\n]
  end

  test "resources with distinct type names pass" do
    assert :ok = silent_verify_for_domains([Fixtures.UniqueDomain])
  end

  defp silent_verify_for_domains(domains) do
    {result, _stderr} =
      ExUnit.CaptureIO.with_io(:standard_error, fn ->
        AshTypescript.Manifest.verify_for_domains(domains)
      end)

    result
  end
end
