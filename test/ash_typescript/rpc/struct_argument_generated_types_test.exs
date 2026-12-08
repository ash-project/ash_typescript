# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.StructArgumentGeneratedTypesTest.Fixtures do
  @moduledoc false
  # Resources reached only as struct values below an input's top level (in a
  # map field, a NewType, a union member, an accepted attribute, an attribute
  # of another struct resource). `Direct` is the control: a struct argument at
  # the top level.

  for name <- [:Direct, :InMap, :InNewType, :InUnion, :InAttribute, :Deep] do
    defmodule Module.concat(__MODULE__, name) do
      @moduledoc false
      use Ash.Resource,
        domain: AshTypescript.Rpc.StructArgumentGeneratedTypesTest.Fixtures.Domain,
        data_layer: Ash.DataLayer.Ets

      attributes do
        uuid_primary_key :id
        attribute :label, :string, public?: true
      end

      actions do
        defaults [:read, create: :*]
      end
    end
  end

  defmodule Outer do
    @moduledoc false
    use Ash.Resource,
      domain: AshTypescript.Rpc.StructArgumentGeneratedTypesTest.Fixtures.Domain,
      data_layer: Ash.DataLayer.Ets

    attributes do
      uuid_primary_key :id

      attribute :inner, :struct,
        public?: true,
        constraints: [
          instance_of: AshTypescript.Rpc.StructArgumentGeneratedTypesTest.Fixtures.Deep
        ]
    end

    actions do
      defaults [:read, create: :*]
    end
  end

  defmodule StructNewType do
    @moduledoc false
    use Ash.Type.NewType,
      subtype_of: :struct,
      constraints: [
        instance_of: AshTypescript.Rpc.StructArgumentGeneratedTypesTest.Fixtures.InNewType
      ]
  end

  defmodule Holder do
    @moduledoc false
    use Ash.Resource,
      domain: AshTypescript.Rpc.StructArgumentGeneratedTypesTest.Fixtures.Domain,
      data_layer: Ash.DataLayer.Ets,
      extensions: [AshTypescript.Resource]

    alias AshTypescript.Rpc.StructArgumentGeneratedTypesTest.Fixtures, as: F

    typescript do
      type_name "SagHolder"
    end

    attributes do
      uuid_primary_key :id
      attribute :owner, :struct, public?: true, constraints: [instance_of: F.InAttribute]
    end

    actions do
      defaults [:read]

      create :create_with_owner do
        accept [:owner]
      end

      action :take_direct, :string do
        argument :who, :struct, allow_nil?: false, constraints: [instance_of: F.Direct]
        run fn _input, _ctx -> {:ok, "ok"} end
      end

      action :take_map, :string do
        argument :payload, :map,
          allow_nil?: false,
          constraints: [fields: [who: [type: :struct, constraints: [instance_of: F.InMap]]]]

        run fn _input, _ctx -> {:ok, "ok"} end
      end

      action :take_new_type, :string do
        argument :who, F.StructNewType, allow_nil?: false
        run fn _input, _ctx -> {:ok, "ok"} end
      end

      action :take_union, :string do
        argument :pick, :union,
          allow_nil?: false,
          constraints: [
            types: [
              hidden: [type: :struct, constraints: [instance_of: F.InUnion]],
              text: [type: :string]
            ]
          ]

        run fn _input, _ctx -> {:ok, "ok"} end
      end

      action :take_outer, :string do
        argument :outer, :struct, allow_nil?: false, constraints: [instance_of: F.Outer]
        run fn _input, _ctx -> {:ok, "ok"} end
      end
    end
  end

  defmodule Domain do
    @moduledoc false
    use Ash.Domain,
      otp_app: :ash_typescript,
      extensions: [AshTypescript.Rpc],
      validate_config_inclusion?: false

    alias AshTypescript.Rpc.StructArgumentGeneratedTypesTest.Fixtures, as: F

    typescript_rpc do
      resource F.Holder do
        rpc_action :sag_create_with_owner, :create_with_owner
        rpc_action :sag_take_direct, :take_direct
        rpc_action :sag_take_map, :take_map
        rpc_action :sag_take_new_type, :take_new_type
        rpc_action :sag_take_union, :take_union
        rpc_action :sag_take_outer, :take_outer
      end
    end

    resources do
      resource F.Holder
      resource F.Outer

      for name <- [:Direct, :InMap, :InNewType, :InUnion, :InAttribute, :Deep] do
        resource Module.concat(F, name)
      end
    end
  end
end

defmodule AshTypescript.Rpc.StructArgumentGeneratedTypesTest do
  @moduledoc """
  Generated input types for action arguments with resource struct types.
  """
  use ExUnit.Case, async: false

  # Snapshot the global config this module mutates so it cannot leak into
  # later test modules.
  setup_all do
    AshTypescript.Test.TestHelpers.restore_application_env_on_exit([:enable_namespace_files])
  end

  setup do
    Application.put_env(:ash_typescript, :enable_namespace_files, false)
    :ok
  end

  describe "TypeScript type generation for struct arguments" do
    test "generates correct input type for assign_to_user action" do
      {:ok, typescript} =
        AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ "assignee: UserInputSchema"
      refute typescript =~ "assignee: UserResourceSchema"
    end

    test "generates correct input type for assign_to_users action with array" do
      {:ok, typescript} =
        AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ "assignees: Array<UserInputSchema>"
      refute typescript =~ "assignees: Array<UserResourceSchema>"
    end

    test "UserInputSchema does not include metadata fields" do
      {:ok, typescript} =
        AshTypescript.Test.CodegenTestHelper.generate_all_content()

      assert typescript =~ "export type UserInputSchema = {"

      lines = String.split(typescript, "\n")

      in_user_input_schema =
        Enum.reduce_while(lines, false, fn line, in_schema ->
          cond do
            String.contains?(line, "export type UserInputSchema = {") -> {:cont, true}
            in_schema and String.contains?(line, "__type") -> {:halt, :found_metadata}
            in_schema and String.contains?(line, "};") -> {:halt, :no_metadata}
            true -> {:cont, in_schema}
          end
        end)

      assert in_user_input_schema == :no_metadata,
             "UserInputSchema should not contain __type metadata"
    end
  end

  describe "struct resources below an input's top level" do
    # Every resource a struct value in an input reaches, at any depth, gets an
    # input schema (and zod/valibot schemas): whatever references one must find
    # it declared.
    test "every referenced schema of a struct resource is declared" do
      manifest =
        AshTypescript.Test.InlineManifest.build!(
          domains: [AshTypescript.Rpc.StructArgumentGeneratedTypesTest.Fixtures.Domain],
          body: nil
        )

      {:ok, content} =
        AshTypescript.Test.CodegenTestHelper.generate_all_content(:ash_typescript,
          manifest: manifest
        )

      prefix = "AshTypescriptRpcStructArgumentGeneratedTypesTestFixtures"

      referenced =
        ~r/\b(#{prefix}\w+?(?:InputSchema|ZodSchema|ValibotSchema))\b/
        |> Regex.scan(content, capture: :all_but_first)
        |> List.flatten()
        |> Enum.uniq()
        |> Enum.sort()

      undeclared =
        Enum.reject(referenced, &(content =~ ~r/export (type|const|interface) #{&1}\b/))

      for name <- ~w(Direct InMap InNewType InUnion InAttribute Outer Deep) do
        assert "#{prefix}#{name}InputSchema" in referenced
      end

      # Known gap, waiting on ash_rpc (handoff X05): a struct resource held only
      # by another struct resource's attribute (`Outer.inner`) gets no input
      # names from ash_rpc's decorator, so codegen can't declare its schemas.
      # When ash_rpc decorates it, this list becomes `[]`.
      assert undeclared ==
               Enum.sort(for(s <- ~w(Input Valibot Zod), do: "#{prefix}Deep#{s}Schema"))
    end
  end
end
