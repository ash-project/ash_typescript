# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Manifest.Verifiers.VerifyMappableTypes do
  @moduledoc false
  # Compile-time check that every type reachable from the manifest can be mapped
  # to a TypeScript type.
  #
  # The manifest generator classifies custom `use Ash.Type` modules it cannot
  # categorize as `kind: :unknown` (module preserved). Codegen can only map such
  # a module when it implements `typescript_type/0`, has a `scalar` entry
  # in the manifest module's `custom_types` section, or has a built-in one (see
  # `AshTypescript.Codegen.TypeMapper.unknown_module_mapping/2`). Anything else
  # fails codegen; this verifier surfaces all offenders at compile time in one
  # aggregated error instead of a mid-codegen raise on the first one. The
  # entries are read from the manifest being verified.
  #
  # `kind: :unknown` types without a module (e.g. generic actions without a
  # declared return type) are skipped — there is nothing to map or to point at.
  #
  # Custom types whose values are maps or structs get their TypeScript from
  # declared fields, so the same error also lists, under their own headings:
  #
  #   * map-like `:unknown` uses (`AshRpc.Introspection.map_like_custom_type?/2`)
  #     without declared fields. ash_rpc rejects those that RPC actions reach
  #     when it decorates the manifest; this covers the rest (for example an
  #     attribute of a resource whose only RPC action is generic);
  #   * declared custom types (`AshRpc.Manifest.Custom.custom_type?/1`
  #     definitions) and map-like `:unknown` uses whose module exports
  #     `typescript_type/0` or is covered by a `scalar` entry (the
  #     manifest's or a built-in), with the migration message.
  #
  # A `scalar` entry rendered through its base type (no `ts_type`) is checked
  # through that base: an unmappable base is listed once, as "the base type
  # of the `scalar` entry for Mod".
  #
  # Checks every type node `AshTypescript.Manifest.TypeUses.positions/1`
  # returns: resource fields (and calculation arguments), entrypoint action
  # inputs, metadata and returns, `manifest.types` definitions (embedded
  # resources included), typed controller route arguments and returns, and
  # typed channel publication returns, each located by its owner and its path
  # from there. References to named types (`:type_ref`) are not descended
  # into, because their definitions are walked as roots — this also makes
  # cycles impossible.

  use Spark.Dsl.Verifier

  alias Ash.Info.Manifest.Type
  alias AshTypescript.Codegen.TypeMapper
  alias AshTypescript.CustomTypes
  alias AshTypescript.CustomTypes.Scalar
  alias AshTypescript.Manifest.{Custom, TypeUses}
  alias Spark.Dsl.Verifier

  @impl true
  def verify(dsl) do
    do_verify(Verifier.get_persisted(dsl, :manifest), Verifier.get_persisted(dsl, :module))
  end

  defp do_verify(%Ash.Info.Manifest{} = manifest, module) do
    # The mapping reads the `custom_types` entries (and named types) from the
    # manifest being verified, not the configured one.
    offenders =
      AshTypescript.with_manifest(manifest, fn ->
        names = Map.new(manifest.types, &{&1.module, &1.name})

        manifest
        |> TypeUses.positions()
        |> Enum.flat_map(fn {owner, path, type} ->
          context = context(owner, path, names)
          declared_type_offenders(owner, path, type, context) ++ check(type, context)
        end)
      end)

    case offenders do
      [] -> :ok
      _ -> {:error, build_error(offenders, manifest, module)}
    end
  end

  # ─────────────────────────────────────────────────────────────────
  # Collection
  # ─────────────────────────────────────────────────────────────────

  # A declared custom type's definition that names its own TypeScript.
  defp declared_type_offenders({:type, mod}, [], %Type{} = type, context) do
    if AshRpc.Manifest.Custom.custom_type?(type) and declares_typescript?(mod),
      do: [{:declares_typescript, mod, context}],
      else: []
  end

  defp declared_type_offenders(_owner, _path, _type, _context), do: []

  # One node; `TypeUses.positions/1` returns the nodes inside it on their own.
  # A `scalar` entry rendered through its base type is mappable when the base
  # is: an unmappable base is reported as the entry's problem.
  defp check(%Type{kind: :unknown, module: mod} = type, context)
       when is_atom(mod) and not is_nil(mod) do
    cond do
      AshRpc.Introspection.map_like_custom_type?(mod, type.constraints) ->
        if declares_typescript?(mod),
          do: [{:declares_typescript, mod, context}],
          else: [{:undeclared, mod, context}]

      base = TypeMapper.scalar_base_type(type) ->
        check_base(base, "the base type of the `scalar` entry for #{inspect(mod)}")

      match?({:ok, _ts}, TypeMapper.unknown_module_mapping(type)) ->
        []

      true ->
        [{:unsupported, mod, context}]
    end
  end

  # Primitives, module-less unknowns (e.g. a generic action without a declared
  # return type: nothing to map or point at), containers (their nodes come
  # separately) and references to named definitions (walked once as roots).
  defp check(_type, _context), do: []

  defp check_base(%Type{kind: :array, item_type: item}, context), do: check_base(item, context)
  defp check_base(%Type{} = base, context), do: check(base, context)

  # Where a node sits, for the error: its owner, then its path from the
  # owner's root node when it is nested.
  defp context(owner, [], names), do: owner_context(owner, names)

  defp context(owner, path, names),
    do: "#{owner_context(owner, names)}, at #{Enum.join(path, ".")}"

  defp owner_context({:field, _kind, name, resource}, _names),
    do: "resource #{inspect(resource)}, field :#{name}"

  defp owner_context({:calculation_argument, calc, arg, resource}, _names),
    do: "resource #{inspect(resource)}, field :#{calc}, argument :#{arg}"

  defp owner_context({:action_argument, name, action, resource, _rpc_names}, _names),
    do: "action :#{action} (#{inspect(resource)}), input :#{name}"

  defp owner_context({:action_metadata, name, action, resource, _rpc_names}, _names),
    do: "action :#{action} (#{inspect(resource)}), metadata :#{name}"

  defp owner_context({:action_returns, action, resource, _rpc_names}, _names),
    do: "action :#{action} (#{inspect(resource)}), return type"

  defp owner_context({:type, mod}, names),
    do: "type #{Map.get(names, mod)} (#{inspect(mod)})"

  defp owner_context({:route_argument, arg, route, source_module}, _names),
    do: "route :#{route} (#{inspect(source_module)}), argument :#{arg}"

  defp owner_context({:route_returns, route, source_module}, _names),
    do: "route :#{route} (#{inspect(source_module)}), returns"

  defp owner_context({:publication, event, resource, channel_module}, _names),
    do: "publication #{inspect(event)} of #{inspect(resource)} on #{inspect(channel_module)}"

  # A TypeScript type declared for a type whose TypeScript comes from its
  # fields: `typescript_type/0`, or a `scalar` entry (the manifest's, else
  # a built-in).
  defp declares_typescript?(mod) do
    (Code.ensure_loaded?(mod) and function_exported?(mod, :typescript_type, 0)) or
      match?(%Scalar{}, Custom.custom_type_entry(nil, mod))
  end

  # ─────────────────────────────────────────────────────────────────
  # Error formatting
  # ─────────────────────────────────────────────────────────────────

  defp build_error(offenders, manifest, module) do
    groups = Enum.group_by(offenders, &elem(&1, 0), &Tuple.delete_at(&1, 0))

    message =
      [
        unsupported_section(groups[:unsupported]),
        undeclared_section(groups[:undeclared], manifest),
        declares_typescript_section(groups[:declares_typescript])
      ]
      |> Enum.reject(&is_nil/1)
      |> Enum.join("\n\n")

    Spark.Error.DslError.exception(
      module: module,
      path: [:typescript_rpc],
      message: message <> "\n"
    )
  end

  defp unsupported_section(nil), do: nil

  defp unsupported_section(offenders) do
    """
    Unsupported types found — AshTypescript cannot map them to TypeScript:

    #{listing(offenders, fn _mod -> nil end)}

    To fix this, either:
      - implement the `typescript_type/0` callback on the type module, or
      - declare it in the manifest module's `custom_types` section (`scalar TheModule, :string`)\
    """
  end

  defp undeclared_section(nil, _manifest), do: nil

  defp undeclared_section(offenders, manifest) do
    hint = manifest.custom |> get_in([:ash_typescript, :custom_types]) |> CustomTypes.hint_fun()

    """
    Undeclared map-like custom types found — their values are maps or structs \
    (`storage_type :map` / composite), but no fields are declared for them:

    #{listing(offenders, hint)}\
    """
  end

  defp declares_typescript_section(nil), do: nil

  defp declares_typescript_section(offenders) do
    """
    Map-like custom types that declare a TypeScript type:

    #{listing(offenders, &declares_typescript_message/1)}\
    """
  end

  defp declares_typescript_message(mod) do
    "`#{inspect(mod)}` is map-like (`storage_type :map` / composite) or declares fields, " <>
      "so its TypeScript type is generated from its fields and can't be declared. " <>
      "Remove `typescript_type/0`, or turn the `scalar` declaration into a `map` one. " <>
      "Declare its fields (a `map` entry in the manifest's `custom_types`, " <>
      "`typescript_fields/0`, or `composite?/1` + `composite_types/1`). " <>
      "For more precise member types, use scalar custom types with their own TS mapping " <>
      "as field types (for example a NewType over `:string` with `typescript_type/0`)."
  end

  # One bullet per module with its sorted locations, then the module's note
  # (when `note.(mod)` isn't `nil`).
  defp listing(offenders, note) do
    offenders
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
    |> Enum.sort_by(fn {mod, _} -> inspect(mod) end)
    |> Enum.map_join("\n\n", fn {mod, contexts} ->
      locations =
        contexts
        |> Enum.uniq()
        |> Enum.sort()
        |> Enum.map_join("\n", &"      - #{&1}")

      case note.(mod) do
        nil -> "  • #{inspect(mod)}\n#{locations}"
        text -> "  • #{inspect(mod)}\n#{locations}\n\n    #{text}"
      end
    end)
  end
end
