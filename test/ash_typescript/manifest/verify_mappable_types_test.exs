# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Manifest.VerifyMappableTypesTest do
  use ExUnit.Case, async: false

  defmodule BareCustomType do
    @moduledoc false
    use Ash.Type

    @impl true
    def storage_type(_), do: :string

    @impl true
    def cast_input(nil, _), do: {:ok, nil}
    def cast_input(value, _) when is_binary(value), do: {:ok, value}
    def cast_input(_, _), do: :error

    @impl true
    def cast_stored(nil, _), do: {:ok, nil}
    def cast_stored(value, _) when is_binary(value), do: {:ok, value}
    def cast_stored(_, _), do: :error

    @impl true
    def dump_to_native(nil, _), do: {:ok, nil}
    def dump_to_native(value, _) when is_binary(value), do: {:ok, value}
    def dump_to_native(_, _), do: :error
  end

  defmodule NamedCustomType do
    @moduledoc false
    use Ash.Type

    def typescript_type, do: "string"

    @impl true
    def storage_type(_), do: :string

    @impl true
    def cast_input(nil, _), do: {:ok, nil}
    def cast_input(value, _) when is_binary(value), do: {:ok, value}
    def cast_input(_, _), do: :error

    @impl true
    def cast_stored(nil, _), do: {:ok, nil}
    def cast_stored(value, _) when is_binary(value), do: {:ok, value}
    def cast_stored(_, _), do: :error

    @impl true
    def dump_to_native(nil, _), do: {:ok, nil}
    def dump_to_native(value, _) when is_binary(value), do: {:ok, value}
    def dump_to_native(_, _), do: :error
  end

  defmodule WrapperType do
    @moduledoc false
    # Declared by `scalar WrapperType, BareCustomType`, whose base is unmappable.
    use AshTypescript.Test.PassThroughType, storage: :string
  end

  defmodule BareArgController do
    @moduledoc false
    use AshTypescript.TypedController

    typed_controller do
      module_name AshTypescript.Manifest.VerifyMappableTypesTest.BareArgPhoenixController

      post :save_code do
        run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "OK") end
        argument :code, AshTypescript.Manifest.VerifyMappableTypesTest.BareCustomType
      end
    end
  end

  defmodule BareReturnController do
    @moduledoc false
    use AshTypescript.TypedController

    typed_controller do
      module_name AshTypescript.Manifest.VerifyMappableTypesTest.BareReturnPhoenixController

      get :current_code do
        returns :map

        constraints fields: [
                      code: [type: AshTypescript.Manifest.VerifyMappableTypesTest.BareCustomType]
                    ]

        run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "OK") end
      end
    end
  end

  defmodule BareEventResource do
    @moduledoc false
    use Ash.Resource, domain: nil, notifiers: [Ash.Notifier.PubSub]

    pub_sub do
      module AshTypescript.Test.TestEndpoint
      prefix "verify_mappable_bare"

      publish :create, [:id],
        event: "bare_created",
        public?: true,
        returns: :map,
        constraints: [
          fields: [code: [type: AshTypescript.Manifest.VerifyMappableTypesTest.BareCustomType]]
        ],
        transform: fn _notification -> %{code: "x"} end
    end

    attributes do
      uuid_primary_key :id
    end

    actions do
      defaults [:read, :create]
    end
  end

  defmodule BareEventChannel do
    @moduledoc false
    use Phoenix.Channel
    use AshTypescript.TypedChannel

    typed_channel do
      topic "verify_mappable_bare:*"

      resource AshTypescript.Manifest.VerifyMappableTypesTest.BareEventResource do
        publish :bare_created
      end
    end

    @impl true
    def join(_topic, _payload, socket), do: {:ok, socket}
  end

  defmodule WrapperResource do
    @moduledoc false
    use Ash.Resource,
      domain: AshTypescript.Manifest.VerifyMappableTypesTest.WrapperDomain,
      data_layer: Ash.DataLayer.Ets,
      extensions: [AshTypescript.Resource]

    typescript do
      type_name "VerifyMappableWrapper"
    end

    attributes do
      uuid_primary_key :id
      attribute :code, AshTypescript.Manifest.VerifyMappableTypesTest.WrapperType, public?: true
    end

    actions do
      defaults [:read]
    end
  end

  defmodule WrapperDomain do
    @moduledoc false
    use Ash.Domain,
      otp_app: :ash_typescript,
      extensions: [AshTypescript.Rpc],
      validate_config_inclusion?: false

    typescript_rpc do
      resource AshTypescript.Manifest.VerifyMappableTypesTest.WrapperResource do
        rpc_action :list_verify_mappable_wrappers, :read
      end
    end

    resources do
      resource AshTypescript.Manifest.VerifyMappableTypesTest.WrapperResource
    end
  end

  describe "routes, publications and scalar bases" do
    test "an unmappable route argument type fails the manifest verifiers" do
      message = verifier_error!(typed_controllers: [BareArgController])

      assert message =~
               "Unsupported types found — AshTypescript cannot map them to TypeScript:\n\n" <>
                 "  • #{inspect(BareCustomType)}\n" <>
                 "      - route :save_code (#{inspect(BareArgController)}), argument :code\n"
    end

    test "an unmappable field of a route's returns fails the manifest verifiers" do
      message = verifier_error!(typed_controllers: [BareReturnController])

      assert message =~
               "  • #{inspect(BareCustomType)}\n" <>
                 "      - route :current_code (#{inspect(BareReturnController)}), " <>
                 "returns, at code\n"
    end

    test "an unmappable field of a publication's returns fails the manifest verifiers" do
      message = verifier_error!(typed_channels: [BareEventChannel])

      assert message =~
               "  • #{inspect(BareCustomType)}\n" <>
                 ~s|      - publication "bare_created" of #{inspect(BareEventResource)} | <>
                 "on #{inspect(BareEventChannel)}, at code\n"
    end

    test "a scalar entry whose base type is unmappable fails the verifiers, as the entry's problem" do
      body =
        quote do
          custom_types do
            scalar AshTypescript.Manifest.VerifyMappableTypesTest.WrapperType,
                   AshTypescript.Manifest.VerifyMappableTypesTest.BareCustomType
          end
        end

      message = verifier_error!(domains: [WrapperDomain], body: body)

      assert message =~
               "  • #{inspect(BareCustomType)}\n" <>
                 "      - the base type of the `scalar` entry for #{inspect(WrapperType)}\n"
    end

    test "a scalar entry over a mappable base type passes" do
      body =
        quote do
          custom_types do
            scalar AshTypescript.Manifest.VerifyMappableTypesTest.WrapperType, :string
          end
        end

      opts = [domains: [WrapperDomain], body: body]

      {result, _stderr} =
        ExUnit.CaptureIO.with_io(:standard_error, fn ->
          AshTypescript.Test.InlineManifest.build!(opts)
          AshTypescript.Manifest.run_verifiers(AshTypescript.Test.InlineManifest.module_for(opts))
        end)

      assert result == :ok
    end
  end

  # The manifest verifiers' error for an inline manifest; flunks when they pass.
  # The verifiers are run explicitly: a module built with `Module.create/3`
  # doesn't reliably raise their errors in the calling process.
  defp verifier_error!(opts) do
    opts = Keyword.merge([domains: [], body: nil], opts)

    {result, _stderr} =
      ExUnit.CaptureIO.with_io(:standard_error, fn ->
        AshTypescript.Test.InlineManifest.build!(opts)
        AshTypescript.Manifest.run_verifiers(AshTypescript.Test.InlineManifest.module_for(opts))
      end)

    case result do
      {:error, message} -> message
      :ok -> flunk("The manifest verifiers passed, but should have failed: #{inspect(opts)}")
    end
  end

  describe "unmappable custom types" do
    test "bare custom type on an attribute is rejected with remediation guidance" do
      defmodule ResourceWithBareAttribute do
        use Ash.Resource,
          domain: nil,
          data_layer: Ash.DataLayer.Ets,
          extensions: [AshTypescript.Resource]

        typescript do
          type_name "ResourceWithBareAttribute"
        end

        attributes do
          uuid_primary_key :id

          attribute :identifier, AshTypescript.Manifest.VerifyMappableTypesTest.BareCustomType do
            public? true
          end
        end

        actions do
          defaults [:read]
        end
      end

      defmodule DomainWithBareAttribute do
        use Ash.Domain, otp_app: :ash_typescript, extensions: [AshTypescript.Rpc]

        typescript_rpc do
          resource ResourceWithBareAttribute do
            rpc_action :list_bare, :read
          end
        end

        resources do
          resource ResourceWithBareAttribute
        end
      end

      assert {:error, message} = silent_verify_for_domains([DomainWithBareAttribute])

      assert message =~ "Unsupported types found"
      assert message =~ "VerifyMappableTypesTest.BareCustomType"
      assert message =~ "field :identifier"
      assert message =~ "typescript_type/0"
      assert message =~ "custom_types"
      refute message =~ "type_mapping_overrides"
    end

    test "bare custom type as an action argument is rejected with action context" do
      defmodule ResourceWithBareArgument do
        use Ash.Resource,
          domain: nil,
          data_layer: Ash.DataLayer.Ets,
          extensions: [AshTypescript.Resource]

        typescript do
          type_name "ResourceWithBareArgument"
        end

        attributes do
          uuid_primary_key :id
        end

        actions do
          defaults [:read]

          read :by_identifier do
            argument :identifier, AshTypescript.Manifest.VerifyMappableTypesTest.BareCustomType
          end
        end
      end

      defmodule DomainWithBareArgument do
        use Ash.Domain, otp_app: :ash_typescript, extensions: [AshTypescript.Rpc]

        typescript_rpc do
          resource ResourceWithBareArgument do
            rpc_action :by_identifier, :by_identifier
          end
        end

        resources do
          resource ResourceWithBareArgument
        end
      end

      assert {:error, message} = silent_verify_for_domains([DomainWithBareArgument])

      assert message =~ "VerifyMappableTypesTest.BareCustomType"
      assert message =~ "action :by_identifier"
      assert message =~ "input :identifier"
    end

    test "bare custom type nested in a typed map field is rejected" do
      defmodule ResourceWithNestedBareType do
        use Ash.Resource,
          domain: nil,
          data_layer: Ash.DataLayer.Ets,
          extensions: [AshTypescript.Resource]

        typescript do
          type_name "ResourceWithNestedBareType"
        end

        attributes do
          uuid_primary_key :id

          attribute :payload, :map do
            public? true

            constraints fields: [
                          identifier: [
                            type: AshTypescript.Manifest.VerifyMappableTypesTest.BareCustomType
                          ]
                        ]
          end
        end

        actions do
          defaults [:read]
        end
      end

      defmodule DomainWithNestedBareType do
        use Ash.Domain, otp_app: :ash_typescript, extensions: [AshTypescript.Rpc]

        typescript_rpc do
          resource ResourceWithNestedBareType do
            rpc_action :list_nested, :read
          end
        end

        resources do
          resource ResourceWithNestedBareType
        end
      end

      assert {:error, message} = silent_verify_for_domains([DomainWithNestedBareType])

      assert message =~ "VerifyMappableTypesTest.BareCustomType"
      assert message =~ "field :payload"
    end
  end

  describe "unmappable custom types inside calculation arguments and tuples" do
    test "a calculation argument is rejected with its field and argument" do
      defmodule ResourceWithBareCalcArgument do
        use Ash.Resource,
          domain: nil,
          data_layer: Ash.DataLayer.Ets,
          extensions: [AshTypescript.Resource]

        typescript do
          type_name "ResourceWithBareCalcArgument"
        end

        attributes do
          uuid_primary_key :id
        end

        calculations do
          calculate :echo, :string, expr("x") do
            public? true
            argument :code, AshTypescript.Manifest.VerifyMappableTypesTest.BareCustomType
          end
        end

        actions do
          defaults [:read]
        end
      end

      defmodule DomainWithBareCalcArgument do
        use Ash.Domain, otp_app: :ash_typescript, extensions: [AshTypescript.Rpc]

        typescript_rpc do
          resource ResourceWithBareCalcArgument do
            rpc_action :list_calc_arg, :read
          end
        end

        resources do
          resource ResourceWithBareCalcArgument
        end
      end

      assert {:error, message} = silent_verify_for_domains([DomainWithBareCalcArgument])

      assert message =~ "Unsupported types found"
      assert message =~ "VerifyMappableTypesTest.BareCustomType"
      assert message =~ "field :echo, argument :code"
    end

    test "a tuple element is rejected" do
      defmodule ResourceWithBareTuple do
        use Ash.Resource,
          domain: nil,
          data_layer: Ash.DataLayer.Ets,
          extensions: [AshTypescript.Resource]

        typescript do
          type_name "ResourceWithBareTuple"
        end

        attributes do
          uuid_primary_key :id

          attribute :pair, :tuple do
            public? true

            constraints fields: [
                          label: [type: :string],
                          code: [
                            type: AshTypescript.Manifest.VerifyMappableTypesTest.BareCustomType
                          ]
                        ]
          end
        end

        actions do
          defaults [:read]
        end
      end

      defmodule DomainWithBareTuple do
        use Ash.Domain, otp_app: :ash_typescript, extensions: [AshTypescript.Rpc]

        typescript_rpc do
          resource ResourceWithBareTuple do
            rpc_action :list_tuple, :read
          end
        end

        resources do
          resource ResourceWithBareTuple
        end
      end

      assert {:error, message} = silent_verify_for_domains([DomainWithBareTuple])

      assert message =~ "VerifyMappableTypesTest.BareCustomType"
      assert message =~ "field :pair"
    end
  end

  describe "unmappable custom types at metadata, return and union member positions" do
    test "action metadata is rejected with its action and metadata field" do
      defmodule ResourceWithBareMetadata do
        use Ash.Resource,
          domain: nil,
          data_layer: Ash.DataLayer.Ets,
          extensions: [AshTypescript.Resource]

        typescript do
          type_name "ResourceWithBareMetadata"
        end

        attributes do
          uuid_primary_key :id
        end

        actions do
          defaults [:read]

          read :read_with_code do
            metadata :code, AshTypescript.Manifest.VerifyMappableTypesTest.BareCustomType
          end
        end
      end

      defmodule DomainWithBareMetadata do
        use Ash.Domain, otp_app: :ash_typescript, extensions: [AshTypescript.Rpc]

        typescript_rpc do
          resource ResourceWithBareMetadata do
            rpc_action :read_with_code, :read_with_code
          end
        end

        resources do
          resource ResourceWithBareMetadata
        end
      end

      assert {:error, message} = silent_verify_for_domains([DomainWithBareMetadata])

      assert message =~ "Unsupported types found"

      assert message =~
               "  • AshTypescript.Manifest.VerifyMappableTypesTest.BareCustomType\n" <>
                 "      - action :read_with_code " <>
                 "(AshTypescript.Manifest.VerifyMappableTypesTest.ResourceWithBareMetadata), " <>
                 "metadata :code"
    end

    test "a generic action's return type is rejected" do
      defmodule ResourceWithBareReturn do
        use Ash.Resource,
          domain: nil,
          data_layer: Ash.DataLayer.Ets,
          extensions: [AshTypescript.Resource]

        typescript do
          type_name "ResourceWithBareReturn"
        end

        attributes do
          uuid_primary_key :id
        end

        actions do
          defaults [:read]

          action :make_code, AshTypescript.Manifest.VerifyMappableTypesTest.BareCustomType do
            run fn _input, _context -> {:ok, "code"} end
          end
        end
      end

      defmodule DomainWithBareReturn do
        use Ash.Domain, otp_app: :ash_typescript, extensions: [AshTypescript.Rpc]

        typescript_rpc do
          resource ResourceWithBareReturn do
            rpc_action :make_code, :make_code
          end
        end

        resources do
          resource ResourceWithBareReturn
        end
      end

      assert {:error, message} = silent_verify_for_domains([DomainWithBareReturn])

      assert message =~ "Unsupported types found"

      assert message =~
               "  • AshTypescript.Manifest.VerifyMappableTypesTest.BareCustomType\n" <>
                 "      - action :make_code " <>
                 "(AshTypescript.Manifest.VerifyMappableTypesTest.ResourceWithBareReturn), " <>
                 "return type"
    end

    test "a union member is rejected with the union's field" do
      defmodule ResourceWithBareUnionMember do
        use Ash.Resource,
          domain: nil,
          data_layer: Ash.DataLayer.Ets,
          extensions: [AshTypescript.Resource]

        typescript do
          type_name "ResourceWithBareUnionMember"
        end

        attributes do
          uuid_primary_key :id

          attribute :choice, :union do
            public? true

            constraints types: [
                          text: [type: :string],
                          code: [
                            type: AshTypescript.Manifest.VerifyMappableTypesTest.BareCustomType
                          ]
                        ]
          end
        end

        actions do
          defaults [:read]
        end
      end

      defmodule DomainWithBareUnionMember do
        use Ash.Domain, otp_app: :ash_typescript, extensions: [AshTypescript.Rpc]

        typescript_rpc do
          resource ResourceWithBareUnionMember do
            rpc_action :list_choices, :read
          end
        end

        resources do
          resource ResourceWithBareUnionMember
        end
      end

      assert {:error, message} = silent_verify_for_domains([DomainWithBareUnionMember])

      assert message =~ "Unsupported types found"

      assert message =~
               "  • AshTypescript.Manifest.VerifyMappableTypesTest.BareCustomType\n" <>
                 "      - resource " <>
                 "AshTypescript.Manifest.VerifyMappableTypesTest.ResourceWithBareUnionMember, " <>
                 "field :choice"
    end
  end

  describe "mappable custom types" do
    test "custom type with typescript_type/0 passes" do
      defmodule ResourceWithNamedType do
        use Ash.Resource,
          domain: nil,
          data_layer: Ash.DataLayer.Ets,
          extensions: [AshTypescript.Resource]

        typescript do
          type_name "ResourceWithNamedType"
        end

        attributes do
          uuid_primary_key :id

          attribute :identifier, AshTypescript.Manifest.VerifyMappableTypesTest.NamedCustomType do
            public? true
          end
        end

        actions do
          defaults [:read]
        end
      end

      defmodule DomainWithNamedType do
        use Ash.Domain, otp_app: :ash_typescript, extensions: [AshTypescript.Rpc]

        typescript_rpc do
          resource ResourceWithNamedType do
            rpc_action :list_named, :read
          end
        end

        resources do
          resource ResourceWithNamedType
        end
      end

      assert silent_verify_for_domains([DomainWithNamedType]) == :ok
    end

    test "bare custom type with a custom_types scalar entry passes" do
      defmodule ResourceWithOverriddenType do
        use Ash.Resource,
          domain: nil,
          data_layer: Ash.DataLayer.Ets,
          extensions: [AshTypescript.Resource]

        typescript do
          type_name "ResourceWithOverriddenType"
        end

        attributes do
          uuid_primary_key :id

          attribute :identifier, AshTypescript.Manifest.VerifyMappableTypesTest.BareCustomType do
            public? true
          end
        end

        actions do
          defaults [:read]
        end
      end

      defmodule DomainWithOverriddenType do
        use Ash.Domain, otp_app: :ash_typescript, extensions: [AshTypescript.Rpc]

        typescript_rpc do
          resource ResourceWithOverriddenType do
            rpc_action :list_overridden, :read
          end
        end

        resources do
          resource ResourceWithOverriddenType
        end
      end

      # Without the entry the type is unmappable.
      assert {:error, _} = silent_verify_for_domains([DomainWithOverriddenType])

      module = AshTypescript.Manifest.VerifyMappableTypesTest.DeclaringManifest

      ExUnit.CaptureIO.with_io(:standard_error, fn ->
        Module.create(
          module,
          quote do
            use AshTypescript.Manifest,
              otp_app: :ash_typescript,
              domains: [AshTypescript.Manifest.VerifyMappableTypesTest.DomainWithOverriddenType]

            custom_types do
              scalar AshTypescript.Manifest.VerifyMappableTypesTest.BareCustomType, :string
            end
          end,
          Macro.Env.location(__ENV__)
        )
      end)

      assert AshTypescript.Manifest.run_verifiers(module) == :ok
    end
  end

  defp silent_verify_for_domains(domains) do
    {result, _stderr} =
      ExUnit.CaptureIO.with_io(:standard_error, fn ->
        AshTypescript.Manifest.verify_for_domains(domains)
      end)

    result
  end
end
