# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Codegen.CustomTypeAliases do
  @moduledoc false
  # TypeScript aliases for declared custom types (`manifest.types` definitions
  # with `AshRpc.Manifest.Custom.custom_type?/1`) and aliased field-bearing
  # NewTypes (TypedStructs and NewTypes over `:map`, `:keyword`, `:tuple` or
  # `:struct` that opt in: a field-less `map` entry or
  # `typescript_type_alias/0`).
  #
  # Every definition with a decorated name gets an exported alias in the shared
  # types file, named by its `typescript` name
  # (`AshTypescript.Manifest.Custom.type_alias_names/1`); NewTypes that don't
  # opt in have none and stay inline everywhere:
  #
  #   * the plain alias (`Money`), every key present, nullable members typed
  #     `T | null`: the shape the runtime sends. Route results, channel payloads
  #     and the alias bodies themselves reference it;
  #   * an input alias, referenced at input positions: the plain alias itself
  #     when the definition's input rendering equals its plain rendering, else a
  #     second alias named `<Name>Input` (`ThemeInput`) whose nullable members
  #     are optional. A definition whose fields reach a non-embedded resource
  #     (`reaches_resource?/1`) has none: its input uses render inline;
  #   * the schema alias, `<Name>TypedMapSchema` (`MoneyTypedMapSchema`): the
  #     fields with the `__type`/`__primitiveFields` field-selection markers,
  #     named after its `__type` like `XResourceSchema` after `"Resource"`,
  #     referenced at schema positions (resource schema fields, array fields as
  #     `MoneyTypedMapSchema & { __array: true }`, union members, generic
  #     action results and their field selection). A definition reaching a
  #     non-embedded resource has none (`schema_name/1`). A partial selection of the
  #     fields (`TypeMapper.build_map_type/2` with a `select` list) is another
  #     type and stays inline. Only the shared types file of codegen with RPC
  #     output has it (`generate/2`): without RPC output nothing renders a
  #     schema position.
  #
  # The bodies are rendered from the definition's own fields
  # (`TypeMapper.expand_plain/1`, `TypeMapper.expand_input/1`,
  # `TypeMapper.expand_schema/1`), so a definition never maps to its own alias;
  # nested aliased types reference their aliases of the same kind. Recursive
  # aliased types are rejected first (`check_recursive_types!/0`).
  #
  # Definitions are read from the configured manifest
  # (`AshTypescript.with_manifest/2` applies); the names were fixed when the
  # manifest was decorated.

  alias Ash.Info.Manifest.Type
  alias AshTypescript.Codegen.TypeMapper
  alias AshTypescript.Manifest.Custom
  alias AshTypescript.TypeSystem.Introspection

  @doc "The definitions that get an alias (`plain_name/1`), sorted by alias name."
  @spec definitions() :: [Type.t()]
  def definitions do
    AshTypescript.manifest().types
    |> Enum.filter(&plain_name/1)
    |> Enum.sort_by(&plain_name/1)
  end

  @doc """
  A definition's plain alias name, or `nil`: the decorated `typescript` name
  of a declared custom type or an aliased field-bearing NewType. This is the
  single gate for map-like aliases: every alias, reference and named schema
  is keyed by it.
  """
  @spec plain_name(Type.t() | nil) :: String.t() | nil
  def plain_name(%Type{} = definition) do
    case Custom.type_alias_names(definition) do
      %{typescript: name} -> name
      _ -> nil
    end
  end

  def plain_name(_), do: nil

  @doc """
  A definition's schema alias name, `<plain name>TypedMapSchema` (named after
  the body's `__type: "TypedMap"`, as `XResourceSchema` is after
  `"Resource"`), or `nil` for a definition without a plain alias or one that
  reaches a non-embedded resource (`reaches_resource?/1`): that resource's
  `XResourceSchema` may not be generated (a type used only in action metadata
  can reach a resource outside every RPC action), so its schema uses render
  inline, where the resource's schema always exists. Schema positions
  reference it.
  """
  @spec schema_name(Type.t() | nil) :: String.t() | nil
  def schema_name(definition) do
    case plain_name(definition) do
      nil -> nil
      name -> if reaches_resource?(definition), do: nil, else: name <> "TypedMapSchema"
    end
  end

  @doc """
  The alias name an input position references for an aliased definition:
  its plain name when the input and plain renderings are equal, else
  `<name>Input`. `nil` for a definition without a plain alias, or one that
  reaches a non-embedded resource (`reaches_resource?/1`): its input uses
  render inline.
  """
  @spec input_name(Type.t() | nil) :: String.t() | nil
  def input_name(definition) do
    case plain_name(definition) do
      nil ->
        nil

      name ->
        cond do
          reaches_resource?(definition) -> nil
          TypeMapper.expand_input(definition) == TypeMapper.expand_plain(definition) -> name
          true -> name <> "Input"
        end
    end
  end

  @doc """
  Throws `{:error, message}` when an aliased definition (`plain_name/1`) in
  the configured manifest contains itself, through arrays, union members,
  typed containers and other named types (`recursion_message/1`); returns
  `:ok` otherwise.
  Resources end the walk: they are referenced by name, not expanded.

  Codegen calls it before rendering any alias or schema, since expanding a
  recursive type's fields (`input_name/1`, the named and inline zod/valibot
  schemas) doesn't terminate.
  """
  @spec check_recursive_types!() :: :ok
  def check_recursive_types! do
    recursive =
      for %Type{} = definition <- AshTypescript.manifest().types,
          plain_name(definition),
          contains_itself?(definition),
          do: definition.module

    case recursive do
      [] -> :ok
      modules -> throw({:error, recursion_message(modules)})
    end
  end

  @doc """
  The codegen error for aliased types that contain themselves:
  `check_recursive_types!/0`, and a cycle among named schemas
  (`AshTypescript.Codegen.SchemaCore.generate_custom_type_schemas/1`).
  """
  @spec recursion_message(Enumerable.t(module())) :: String.t()
  def recursion_message(modules) do
    modules = modules |> Enum.map(&inspect/1) |> Enum.sort() |> Enum.join(", ")

    """
    These aliased types contain themselves, directly or through other named types: \
    #{modules}.

    Recursive aliased types aren't supported: codegen expands their fields into \
    their input aliases and zod/valibot schemas, which doesn't end for a type that contains \
    itself, and a named schema would have to be defined before itself; expand the type to \
    a fixed depth.
    """
  end

  defp contains_itself?(%Type{module: module} = definition) do
    [definition]
    |> Introspection.reachable_nodes()
    |> Enum.any?(&match?(%Type{kind: :type_ref, module: ^module}, &1))
  end

  @doc """
  True when a definition's fields reach a non-embedded resource, through
  arrays, union members, typed containers and other named types (declared or
  not). Embedded resources end the walk.

  Such an aliased type gets no `Input` alias (`input_name/1`) and no named
  zod/valibot schemas (`AshTypescript.Codegen.SchemaCore.custom_type_schema_name/2`):
  a non-embedded resource has no input schema and no zod/valibot schema to
  reference, and its schema alias (`schema_name/1`) might name an
  `XResourceSchema` that isn't generated, so those uses render inline. Only
  its plain alias is generated.
  """
  @spec reaches_resource?(Type.t()) :: boolean()
  def reaches_resource?(%Type{} = definition), do: reaches_kind?(definition, [:resource])

  @doc """
  True when a definition's fields reach a resource or an embedded resource,
  walked like `reaches_resource?/1`. Codegen without RPC output emits no
  resource schemas, so it leaves such definitions' named schemas out
  (`AshTypescript.Codegen.SchemaCore.generate_custom_type_schemas/2`).
  """
  @spec reaches_any_resource?(Type.t()) :: boolean()
  def reaches_any_resource?(%Type{} = definition),
    do: reaches_kind?(definition, [:resource, :embedded_resource])

  defp reaches_kind?(definition, kinds) do
    [definition]
    |> Introspection.reachable_nodes()
    |> Enum.any?(&(&1.kind in kinds))
  end

  @doc """
  The aliased definitions (`plain_name/1`) that `roots`
  (`%Ash.Info.Manifest.Type{}` nodes) reach through arrays, union members,
  typed containers and named types, aliased ones' fields included, sorted
  like `definitions/0`. Resources end the walk.
  """
  @spec reachable([Type.t()]) :: [Type.t()]
  def reachable(roots) do
    definitions =
      for %Type{kind: :type_ref, module: module} <- Introspection.reachable_nodes(roots),
          definition = Introspection.named_type_definition(module),
          plain_name(definition),
          uniq: true,
          do: definition

    Enum.sort_by(definitions, &plain_name/1)
  end

  @doc """
  The `export type` block of the aliases of `definitions` (by default every
  aliased definition, `definitions/0`), one per line under a
  `// Declared custom types` comment; `""` when there are none. Each
  definition's plain alias, then its `Input` alias when it has one, then,
  with `schemas?: true` (codegen with RPC output), its schema alias.
  """
  @spec generate([Type.t()], keyword()) :: String.t()
  def generate(definitions \\ definitions(), opts \\ [])

  def generate([], _opts), do: ""

  def generate(definitions, opts) do
    schemas? = Keyword.get(opts, :schemas?, false)
    lines = Enum.flat_map(definitions, &alias_lines(&1, schemas?))
    Enum.join(["// Declared custom types" | lines], "\n")
  end

  defp alias_lines(definition, schemas?) do
    name = plain_name(definition)
    plain = "export type #{name} = #{TypeMapper.expand_plain(definition)};"

    input =
      case input_name(definition) do
        input when input in [nil, name] -> []
        input -> ["export type #{input} = #{TypeMapper.expand_input(definition)};"]
      end

    schema =
      case schema_name(definition) do
        schema when schemas? and is_binary(schema) ->
          ["export type #{schema} = #{TypeMapper.expand_schema(definition)};"]

        _ ->
          []
      end

    [plain | input] ++ schema
  end
end
