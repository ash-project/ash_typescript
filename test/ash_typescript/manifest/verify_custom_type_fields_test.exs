# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Manifest.VerifyCustomTypeFieldsTest do
  @moduledoc """
  `VerifyCustomTypeFields`: malformed `custom_type_fields` entries and
  `typescript_fields/0` declarations, non-scalar declared fields and invalid
  sub-field client names fail compilation; composite types with non-scalar
  fields only warn.
  """
  # Tests change the global `custom_type_fields` config.
  use ExUnit.Case, async: false

  alias AshTypescript.Test.ThirdParty.Coordinates

  setup do
    AshTypescript.Test.TestHelpers.restore_application_env_on_exit([
      :custom_type_fields,
      :type_mapping_overrides,
      :output_field_formatter
    ])
  end

  defmodule MapTypeBase do
    @moduledoc false
    defmacro __using__(_opts) do
      quote do
        use Ash.Type

        @impl true
        def storage_type(_), do: :map

        @impl true
        def cast_input(value, _), do: {:ok, value}

        @impl true
        def cast_stored(value, _), do: {:ok, value}

        @impl true
        def dump_to_native(value, _), do: {:ok, value}

        def typescript_type_name, do: "Record<string, any>"
      end
    end
  end

  defmodule NonScalarFieldsType do
    @moduledoc false
    use AshTypescript.Manifest.VerifyCustomTypeFieldsTest.MapTypeBase

    def typescript_fields, do: [ok: [type: :string], inner: [type: AshTypescript.Test.Palette]]
  end

  defmodule MalformedFieldsType do
    @moduledoc false
    use AshTypescript.Manifest.VerifyCustomTypeFieldsTest.MapTypeBase

    def typescript_fields, do: [a: [allow_nil?: false], b: [type: :string, unknown: 1]]
  end

  defmodule NotAListFieldsType do
    @moduledoc false
    use AshTypescript.Manifest.VerifyCustomTypeFieldsTest.MapTypeBase

    def typescript_fields, do: []
  end

  defmodule ClientNamedFieldsType do
    @moduledoc false
    use AshTypescript.Manifest.VerifyCustomTypeFieldsTest.MapTypeBase

    def typescript_fields do
      [a: [type: :string, client_name: "specA"], b: [type: {:array, :integer}]]
    end
  end

  defmodule BadFieldNamesType do
    @moduledoc false
    use AshTypescript.Manifest.VerifyCustomTypeFieldsTest.MapTypeBase

    def typescript_fields, do: [a: [type: :string], b: [type: :string]]
    def typescript_field_names, do: %{a: "not-valid", b: "fine"}
  end

  defmodule NewNonScalarType do
    @moduledoc false
    # Reached only through this NewType, NonScalarFieldsType's
    # typescript_fields/0 is still checked: the NewType inherits them.
    use Ash.Type.NewType,
      subtype_of: AshTypescript.Manifest.VerifyCustomTypeFieldsTest.NonScalarFieldsType

    def typescript_type_name, do: "Record<string, any>"
  end

  defmodule NewSharedNamesType do
    @moduledoc false
    # Its own typescript_field_names/0 gives `b` the client name of `a`.
    use Ash.Type.NewType,
      subtype_of: AshTypescript.Manifest.VerifyCustomTypeFieldsTest.ClientNamedFieldsType

    def typescript_type_name, do: "Record<string, any>"
    def typescript_field_names, do: %{b: "specA"}
  end

  defmodule NewClientNamedType do
    @moduledoc false
    use Ash.Type.NewType,
      subtype_of: AshTypescript.Manifest.VerifyCustomTypeFieldsTest.ClientNamedFieldsType

    def typescript_type_name, do: "Record<string, any>"
  end

  defmodule NewTypedMap do
    @moduledoc false
    use Ash.Type.NewType, subtype_of: :map, constraints: [fields: [a: [type: :string]]]
  end

  defmodule CompositeWithMapField do
    @moduledoc false
    use AshTypescript.Manifest.VerifyCustomTypeFieldsTest.MapTypeBase

    @impl true
    def composite?(_), do: true

    @impl true
    def composite_types(_),
      do: [{:x, :x, :integer, []}, {:inner, :inner, :map, [fields: [a: [type: :string]]]}]
  end

  defmodule PlainResource do
    @moduledoc false
    use Ash.Resource,
      domain: nil,
      data_layer: Ash.DataLayer.Ets,
      extensions: [AshTypescript.Resource]

    typescript do
      type_name "VerifyCustomTypeFieldsPlain"
    end

    attributes do
      uuid_primary_key :id
      attribute :name, :string, public?: true
    end

    actions do
      defaults [:read]
    end
  end

  defmodule PlainDomain do
    @moduledoc false
    use Ash.Domain, otp_app: :ash_typescript, extensions: [AshTypescript.Rpc]

    typescript_rpc do
      resource PlainResource do
        rpc_action :list_verify_custom_type_fields_plain, :read
      end
    end

    resources do
      resource PlainResource
    end
  end

  # One resource and domain per custom type, each type on an attribute.
  for {suffix, type} <- [
        NonScalar: NonScalarFieldsType,
        Malformed: MalformedFieldsType,
        NotAList: NotAListFieldsType,
        ClientNamed: ClientNamedFieldsType,
        BadFieldNames: BadFieldNamesType,
        NewNonScalar: NewNonScalarType,
        NewSharedNames: NewSharedNamesType,
        NewClientNamed: NewClientNamedType
      ] do
    resource = Module.concat(__MODULE__, "#{suffix}Resource")
    domain = Module.concat(__MODULE__, "#{suffix}Domain")

    defmodule resource do
      @moduledoc false
      use Ash.Resource,
        domain: nil,
        data_layer: Ash.DataLayer.Ets,
        extensions: [AshTypescript.Resource]

      typescript do
        type_name "VerifyCustomTypeFields#{suffix}"
      end

      attributes do
        uuid_primary_key :id
        attribute :value, type, public?: true
      end

      actions do
        defaults [:read]
      end
    end

    defmodule domain do
      @moduledoc false
      use Ash.Domain, otp_app: :ash_typescript, extensions: [AshTypescript.Rpc]

      typescript_rpc do
        resource resource do
          rpc_action :"list_verify_custom_type_fields_#{Macro.underscore(to_string(suffix))}",
                     :read
        end
      end

      resources do
        resource resource
      end
    end
  end

  defmodule CompositeResource do
    @moduledoc false
    use Ash.Resource,
      domain: nil,
      data_layer: Ash.DataLayer.Ets,
      extensions: [AshTypescript.Resource]

    typescript do
      type_name "VerifyCustomTypeFieldsComposite"
    end

    attributes do
      uuid_primary_key :id

      attribute :first, AshTypescript.Manifest.VerifyCustomTypeFieldsTest.CompositeWithMapField,
        public?: true

      attribute :second, AshTypescript.Manifest.VerifyCustomTypeFieldsTest.CompositeWithMapField,
        public?: true
    end

    actions do
      defaults [:read]
    end
  end

  defmodule CompositeDomain do
    @moduledoc false
    use Ash.Domain, otp_app: :ash_typescript, extensions: [AshTypescript.Rpc]

    typescript_rpc do
      resource CompositeResource do
        rpc_action :list_verify_custom_type_fields_composite, :read
      end
    end

    resources do
      resource CompositeResource
    end
  end

  defmodule RaisingStorageType do
    @moduledoc false
    # Its storage type needs its real constraints: `storage_type/1` raises at
    # the default ones, as some third-party types do.
    use Ash.Type

    @impl true
    def constraints, do: [storage_type: [type: :atom]]

    @impl true
    def storage_type(constraints), do: Keyword.fetch!(constraints, :storage_type)

    @impl true
    def cast_input(value, _), do: {:ok, value}

    @impl true
    def cast_stored(value, _), do: {:ok, value}

    @impl true
    def dump_to_native(value, _), do: {:ok, value}

    def typescript_type_name, do: "string"
  end

  defmodule RaisingCompositeType do
    @moduledoc false
    # `composite?/1` raises at the default constraints.
    use Ash.Type

    @impl true
    def constraints, do: [parts: [type: :integer]]

    @impl true
    def storage_type(_), do: :string

    @impl true
    def composite?(constraints), do: Keyword.fetch!(constraints, :parts) > 1

    @impl true
    def cast_input(value, _), do: {:ok, value}

    @impl true
    def cast_stored(value, _), do: {:ok, value}

    @impl true
    def dump_to_native(value, _), do: {:ok, value}

    def typescript_type_name, do: "string"
  end

  defmodule RaisingResource do
    @moduledoc false
    use Ash.Resource,
      domain: nil,
      data_layer: Ash.DataLayer.Ets,
      extensions: [AshTypescript.Resource]

    typescript do
      type_name "VerifyCustomTypeFieldsRaising"
    end

    attributes do
      uuid_primary_key :id

      attribute :stored, AshTypescript.Manifest.VerifyCustomTypeFieldsTest.RaisingStorageType,
        constraints: [storage_type: :string],
        public?: true

      attribute :parts, AshTypescript.Manifest.VerifyCustomTypeFieldsTest.RaisingCompositeType,
        constraints: [parts: 1],
        public?: true
    end

    actions do
      defaults [:read]
    end
  end

  defmodule RaisingDomain do
    @moduledoc false
    use Ash.Domain, otp_app: :ash_typescript, extensions: [AshTypescript.Rpc]

    typescript_rpc do
      resource RaisingResource do
        rpc_action :list_verify_custom_type_fields_raising, :read
      end
    end

    resources do
      resource RaisingResource
    end
  end

  @config_label "config :ash_typescript, custom_type_fields:"

  describe "the test app" do
    test "the test app compiles, without warnings" do
      assert {:ok, stderr} = verify([AshTypescript.Test.Domain])
      refute stderr =~ "is a composite type with non-scalar fields"
    end
  end

  describe "raising type callbacks" do
    test "a type whose callbacks raise at the default constraints compiles" do
      assert verify([RaisingDomain]) == {:ok, ""}
    end
  end

  describe "custom_type_fields entries" do
    test "non-scalar config field, whether the manifest reaches the type or not" do
      put_custom_type_fields([
        {Coordinates,
         [lat: [type: :float], area: [type: :map, constraints: [fields: [a: [type: :string]]]]]}
      ])

      assert {:error, message} = verify([PlainDomain])

      assert message =~ "Invalid custom type field declarations found:"
      assert message =~ "  • AshTypescript.Test.ThirdParty.Coordinates\n"
      assert message =~ "- #{@config_label} field :area has a non-scalar type :map with fields\n"
      refute message =~ "field :lat"

      assert message =~
               "Declared fields of map-like custom types must have scalar types in 0.19.x"

      assert message =~ "remove the declaration: the type stays\nselectable bare until 0.20."
    end

    test "a config field of another map-like type is non-scalar" do
      put_custom_type_fields([{Coordinates, [palette: [type: AshTypescript.Test.Palette]]}])

      assert {:error, message} = verify([PlainDomain])

      assert message =~
               "- #{@config_label} field :palette has a non-scalar type AshTypescript.Test.Palette\n"
    end

    test "config entry for a non-map-like type" do
      put_custom_type_fields([{AshTypescript.Test.CustomIdentifier, [a: [type: :string]]}])

      assert {:error, message} = verify([PlainDomain])

      assert message =~ "  • AshTypescript.Test.CustomIdentifier\n"

      assert message =~
               "- #{@config_label} the type is not a map-like custom type " <>
                 "(storage_type :map, or composite?/1): " <>
                 "a custom_type_fields entry only applies to those\n"
    end

    test "config entry for a module that isn't an Ash type" do
      put_custom_type_fields([{NoSuchModule, [a: [type: :string]]}])

      assert {:error, message} = verify([PlainDomain])

      assert message =~ "  • NoSuchModule\n"
      assert message =~ "the type is not a map-like custom type"
    end

    test "config entries for Money and map-like types are accepted" do
      put_custom_type_fields([
        {AshMoney.Types.Money, [currency: [type: :string], amount: [type: :decimal]]},
        {Coordinates,
         [
           lat: [
             type: :float,
             allow_nil?: false,
             constraints: [min: -90],
             description: "Latitude",
             client_name: "latitude"
           ],
           tags: [type: {:array, :string}, description: nil]
         ]}
      ])

      assert {:ok, _stderr} = verify([PlainDomain])
    end

    test "malformed config entries" do
      for {entries, header, line} <- [
            {[{Coordinates, []}], "AshTypescript.Test.ThirdParty.Coordinates",
             "custom_type_fields entries must be {Module, [field: [type: …]]}, got: []"},
            {[{Coordinates, :not_a_list}], "AshTypescript.Test.ThirdParty.Coordinates",
             "custom_type_fields entries must be {Module, [field: [type: …]]}, got: :not_a_list"},
            {[{Coordinates, [{"lat", [type: :float]}]}],
             "AshTypescript.Test.ThirdParty.Coordinates",
             ~s(custom_type_fields entries must be {Module, [field: [type: …]]}, ) <>
               ~s(got: {"lat", [type: :float]})},
            {[{Coordinates, [lat: [:float]]}], "AshTypescript.Test.ThirdParty.Coordinates",
             "custom_type_fields entries must be {Module, [field: [type: …]]}, got: {:lat, [:float]}"},
            {[{Coordinates, [lat: [allow_nil?: false]]}],
             "AshTypescript.Test.ThirdParty.Coordinates",
             "#{@config_label} field :lat needs :type"},
            {[{Coordinates, [lat: [type: :float], lat: [type: :float]]}],
             "AshTypescript.Test.ThirdParty.Coordinates",
             "#{@config_label} field :lat is declared more than once"},
            {[{Coordinates, [lat: [type: :float, default: 1]]}],
             "AshTypescript.Test.ThirdParty.Coordinates",
             "#{@config_label} field :lat has an unknown option :default (allowed: :type, " <>
               ":constraints, :allow_nil?, :description, :client_name)"},
            {[{Coordinates, [lat: [type: :float, constraints: :bad]]}],
             "AshTypescript.Test.ThirdParty.Coordinates",
             "#{@config_label} field :lat has an invalid :constraints (must be a keyword list)"},
            {[{Coordinates, [lat: [type: :float, allow_nil?: "no"]]}],
             "AshTypescript.Test.ThirdParty.Coordinates",
             "#{@config_label} field :lat has an invalid :allow_nil? (must be a boolean)"},
            {[{Coordinates, [lat: [type: :float, description: :text]]}],
             "AshTypescript.Test.ThirdParty.Coordinates",
             "#{@config_label} field :lat has an invalid :description (must be a string or nil)"},
            {[{Coordinates, [lat: [type: :float, client_name: :lat]]}],
             "AshTypescript.Test.ThirdParty.Coordinates",
             "#{@config_label} field :lat has an invalid :client_name (must be a string)"},
            {[{Coordinates, [lat: [type: :no_such_type]]}],
             "AshTypescript.Test.ThirdParty.Coordinates",
             "#{@config_label} field :lat has type :no_such_type, which is not an Ash type"},
            {[{Coordinates, [lat: [type: :float]]}, {Coordinates, [lng: [type: :float]]}],
             "AshTypescript.Test.ThirdParty.Coordinates",
             "#{@config_label} the type has more than one entry"},
            {[:nope], "config :ash_typescript, custom_type_fields",
             "custom_type_fields entries must be {Module, [field: [type: …]]}, got: :nope"},
            {:nope, "config :ash_typescript, custom_type_fields",
             "custom_type_fields must be a list of {Module, [field: [type: …]]} entries, " <>
               "got: :nope"}
          ] do
        put_custom_type_fields(entries)

        assert {:error, message} = verify([PlainDomain]), inspect(entries)
        assert message =~ "Invalid custom type field declarations found:", inspect(entries)
        assert message =~ "  • #{header}\n      - #{line}\n", "#{inspect(entries)}\n#{message}"
      end
    end

    test "invalid client name" do
      put_custom_type_fields([{Coordinates, [lat: [type: :float, client_name: "not-valid"]]}])

      assert {:error, message} = verify([PlainDomain])

      assert message =~
               ~s(- #{@config_label} client name "not-valid" of field :lat is not a TypeScript identifier\n)
    end

    test "a formatter-made client name that isn't an identifier" do
      put_custom_type_fields([{Coordinates, ["lat-deg": [type: :float]]}])

      assert {:error, message} = verify([PlainDomain])

      assert message =~
               ~s(- #{@config_label} client name "lat-deg" of field :"lat-deg" is not a TypeScript identifier\n)
    end

    test "client names used by more than one field" do
      put_custom_type_fields([
        {Coordinates,
         [lat: [type: :float, client_name: "lng"], lng: [type: :float], alt: [type: :float]]}
      ])

      assert {:error, message} = verify([PlainDomain])

      assert message =~
               ~s(- #{@config_label} client name "lng" is used by more than one field \(:lat, :lng\)\n)
    end

    test "client names follow the output formatter" do
      put_custom_type_fields([
        {Coordinates, [recorded_on: [type: :date], recordedOn: [type: :date]]}
      ])

      assert {:error, message} = verify([PlainDomain])
      assert message =~ ~s(client name "recordedOn" is used by more than one field)

      Application.put_env(:ash_typescript, :output_field_formatter, {Atom, :to_string})
      assert {:ok, _stderr} = verify([PlainDomain])
    end
  end

  describe "typescript_fields/0" do
    test "non-scalar typescript_fields field" do
      assert {:error, message} = verify([__MODULE__.NonScalarDomain])

      assert message =~
               "  • AshTypescript.Manifest.VerifyCustomTypeFieldsTest.NonScalarFieldsType\n"

      assert message =~
               "- typescript_fields/0: field :inner has a non-scalar type AshTypescript.Test.Palette\n"

      refute message =~ "field :ok"
    end

    test "malformed typescript_fields" do
      assert {:error, message} = verify([__MODULE__.MalformedDomain])

      assert message =~
               "  • AshTypescript.Manifest.VerifyCustomTypeFieldsTest.MalformedFieldsType\n"

      assert message =~ "- typescript_fields/0: field :a needs :type\n"
      assert message =~ "- typescript_fields/0: field :b has an unknown option :unknown"

      assert {:error, message} = verify([__MODULE__.NotAListDomain])

      assert message =~
               "- typescript_fields/0 must return a non-empty keyword list of field specs, got: []\n"
    end

    test "client_name in typescript_fields specs is accepted" do
      assert {:ok, _stderr} = verify([__MODULE__.ClientNamedDomain])
    end

    test "typescript_field_names/0 client names are checked" do
      assert {:error, message} = verify([__MODULE__.BadFieldNamesDomain])

      assert message =~
               ~s(- typescript_fields/0: client name "not-valid" of field :a is not a TypeScript identifier\n)

      refute message =~ "field :b"
    end

    test "a config entry wins over typescript_fields, which is then not checked" do
      put_custom_type_fields([{MalformedFieldsType, [a: [type: :string]]}])

      assert {:ok, _stderr} = verify([__MODULE__.MalformedDomain])
    end

    test "unreached typescript_fields are not checked" do
      assert {:ok, _stderr} = verify([PlainDomain])
    end
  end

  describe "NewTypes" do
    test "a config entry may declare the fields of a NewType over a map-like type" do
      put_custom_type_fields([
        {AshTypescript.Test.PositiveMoney, [amount: [type: :decimal]]},
        {AshTypescript.Test.GridPoint, [x: [type: :integer, client_name: "east"]]}
      ])

      assert {:ok, _stderr} = verify([PlainDomain])
    end

    test "a config entry for a NewType over a type the manifest classifies is an error" do
      put_custom_type_fields([{NewTypedMap, [a: [type: :string]]}])

      assert {:error, message} = verify([PlainDomain])

      assert message =~ "  • AshTypescript.Manifest.VerifyCustomTypeFieldsTest.NewTypedMap\n"

      assert message =~
               "- #{@config_label} the type is a NewType over Ash.Type.Map, not over a " <>
                 "map-like custom type: a custom_type_fields entry only applies to " <>
                 "map-like custom types and NewTypes over them\n"
    end

    test "the typescript_fields/0 a NewType inherits are checked, reached through it only" do
      assert {:error, message} = verify([__MODULE__.NewNonScalarDomain])

      assert message =~
               "  • AshTypescript.Manifest.VerifyCustomTypeFieldsTest.NewNonScalarType\n"

      assert message =~
               "- typescript_fields/0 of AshTypescript.Manifest.VerifyCustomTypeFieldsTest.NonScalarFieldsType: " <>
                 "field :inner has a non-scalar type AshTypescript.Test.Palette\n"
    end

    test "a NewType's client names are checked, its typescript_field_names/0 included" do
      assert {:ok, _stderr} = verify([__MODULE__.NewClientNamedDomain])
      assert {:error, message} = verify([__MODULE__.NewSharedNamesDomain])

      assert message =~
               "  • AshTypescript.Manifest.VerifyCustomTypeFieldsTest.NewSharedNamesType\n"

      assert message =~
               ~s(client name "specA" is used by more than one field \(:a, :b\)\n)
    end
  end

  describe "composite types" do
    test "0.19.3-style composite type with a map field still compiles, with a warning" do
      # The first call may also compile the inline manifest, which runs the
      # verifiers an extra time; the second runs them once, so the warning is
      # counted for one run.
      assert {:ok, _stderr} = verify([CompositeDomain])
      assert {:ok, stderr} = verify([CompositeDomain])

      assert stderr =~
               "AshTypescript: AshTypescript.Manifest.VerifyCustomTypeFieldsTest.CompositeWithMapField " <>
                 "is a composite type with non-scalar fields (:inner), so it\n" <>
                 "stays selectable bare only in 0.19.x. 0.20 selects composite types by\n" <>
                 "sub-field; see the 0.20 upgrade guide."

      assert length(String.split(stderr, "is a composite type with non-scalar fields")) == 2
    end

    test "a non-scalar config field of a composite type is an error, not the warning" do
      put_custom_type_fields([
        {CompositeWithMapField,
         [inner: [type: :map, constraints: [fields: [a: [type: :string]]]]]}
      ])

      {result, stderr} =
        ExUnit.CaptureIO.with_io(:standard_error, fn ->
          AshTypescript.Manifest.verify_for_domains([CompositeDomain])
        end)

      assert {:error, message} = result
      assert message =~ "- #{@config_label} field :inner has a non-scalar type :map with fields\n"
      refute stderr =~ "is a composite type with non-scalar fields"
    end

    test "no warning when a config entry declares the composite type's fields" do
      put_custom_type_fields([{CompositeWithMapField, [x: [type: :integer]]}])

      assert {:ok, stderr} = verify([CompositeDomain])
      refute stderr =~ "is a composite type with non-scalar fields"
    end
  end

  defp put_custom_type_fields(entries),
    do: Application.put_env(:ash_typescript, :custom_type_fields, entries)

  # `{:ok, stderr}` or `{:error, message}`.
  defp verify(domains) do
    {result, stderr} =
      ExUnit.CaptureIO.with_io(:standard_error, fn ->
        AshTypescript.Manifest.verify_for_domains(domains)
      end)

    case result do
      :ok -> {:ok, stderr}
      {:error, message} -> {:error, message}
    end
  end
end
