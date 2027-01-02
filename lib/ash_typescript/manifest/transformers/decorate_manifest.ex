# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Manifest.Transformers.DecorateManifest do
  @moduledoc false
  # Runs after `BuildManifest` and decorates the persisted `%Ash.Info.Manifest{}`
  # with ash_typescript-specific metadata.
  #
  # After this transformer, every persisted lookup — `:manifest`,
  # `:resource_lookup`, `:action_lookup`, `:type_lookup` — refers to the
  # *decorated* spec. Downstream readers (verifiers, runtime, codegen) should
  # pull the manifest and lookups from here.
  #
  # The manifest is decorated twice: `AshRpc.Manifest.Decorator` (driven by
  # `AshTypescript.RpcMappingSource`) writes `custom.ash_rpc`, then
  # `AshTypescript.Manifest.Decorator` writes `custom.ash_typescript`. The
  # embedded `custom.ash_rpc.lookups` are rebuilt last so they carry both.
  #
  # Between the two, `AshTypescript.Manifest.TypedRoutes` decorates the typed
  # controller routes and typed channel publications `BuildManifest` persisted,
  # and stores them under `custom.ash_typescript.routes` / `.publications`.
  # The `custom_types` declarations and built-ins `NormalizeCustomTypes`
  # persisted are stored beside them, under `custom.ash_typescript.custom_types`,
  # and the `typed_channels:` list under `custom.ash_typescript.typed_channels`.
  # The domains the manifest was built from (`domains:`, else the otp_app's)
  # go under `custom.ash_typescript.domains`: codegen reads them from there,
  # never from the otp_app. So does the `rpc_profile:` module, under
  # `custom.ash_typescript.rpc_profile`, for `AshTypescript.run_typed_query/4`.
  #
  # ash_rpc's decorator and `TypedRoutes` get the same `custom_type_fields:` closure over those
  # declarations and built-ins (`AshTypescript.CustomTypes.fields_for/3`), and
  # the route and publication types go to ash_rpc's decorator as
  # `extra_types:`, so their declared custom types get definitions in
  # `manifest.types`. The rejection of an undeclared map-like custom type (RPC
  # actions, typed queries, routes and publications) carries the hint closed
  # over the same declarations (`AshTypescript.CustomTypes.hint/3`), so it
  # also says to remove a `scalar` entry that covers the type.
  # `AshTypescript.Manifest.Decorator` gets the declarations too, for the
  # names of the aliases and schemas of declared custom types and of the
  # field-bearing NewTypes that opt into an alias. A `typescript_type_alias/0`
  # that returns anything but a string, and a field-bearing or union NewType
  # that exports `typescript_type/0` (aliased or not: its TypeScript comes
  # from its fields), are a `Spark.Error.DslError`
  # (`AshTypescript.CustomTypes.check_alias_names/2`). So is, checked first, a
  # reached type module exporting `typescript_type_name/0` or
  # `typescript_alias_name/0`, the callbacks' former names: the error names
  # `typescript_type/0` / `typescript_type_alias/0`, or says to remove
  # `typescript_type_name/0` from a type whose TypeScript comes from its
  # fields (`AshTypescript.CustomTypes.check_renamed_callbacks/1`).
  #
  # Before any decoration, each rpc_action's `show_metadata` is checked
  # against its action's metadata (`VerifyRpc.check_show_metadata/1`), so the
  # error names the DSL option rather than ash_rpc's `exposed_metadata_fields`.
  #
  # Last, the fully decorated manifest's client names (the keys of generated
  # objects), binding names (the functions, consts, types and schemas
  # generated for RPC actions, typed queries and routes, and typed channel
  # events and their payload types) and static type
  # aliases are checked (`AshTypescript.Manifest.NameCheck`): every
  # invalid one fails the compile in one `Spark.Error.DslError`, at path
  # `[:names]`, before anything is persisted.

  use Spark.Dsl.Transformer

  alias AshTypescript.Manifest.Custom
  alias AshTypescript.Manifest.Decorator
  alias AshTypescript.Manifest.NameCheck
  alias AshTypescript.Manifest.TypedRoutes
  alias AshTypescript.Manifest.Verifiers.VerifyRpc
  alias Spark.Dsl.Transformer

  @impl true
  def after?(AshTypescript.Manifest.Transformers.BuildManifest), do: true
  def after?(_), do: false

  @impl true
  def transform(dsl_state) do
    manifest = Transformer.get_persisted(dsl_state, :manifest)
    custom_types = Transformer.get_persisted(dsl_state, :custom_types)
    fields_fun = AshTypescript.CustomTypes.fields_fun(custom_types)
    hint_fun = AshTypescript.CustomTypes.hint_fun(custom_types)
    routes = Transformer.get_persisted(dsl_state, :typed_routes, [])
    publications = Transformer.get_persisted(dsl_state, :typed_publications, [])

    with :ok <- check_show_metadata(dsl_state) do
      decorate(dsl_state, manifest, custom_types, fields_fun, hint_fun, routes, publications)
    end
  end

  defp decorate(dsl_state, manifest, custom_types, fields_fun, hint_fun, routes, publications) do
    rpc_decorated =
      manifest
      |> AshRpc.Manifest.Decorator.decorate(AshTypescript.RpcMappingSource,
        custom_type_fields: fields_fun,
        custom_type_fields_hint: hint_fun,
        extra_types: TypedRoutes.types(routes, publications)
      )
      |> TypedRoutes.decorate(routes, publications, fields_fun, hint_fun)

    with :ok <- check_renamed_callbacks(dsl_state, rpc_decorated),
         :ok <- check_alias_names(dsl_state, rpc_decorated, custom_types) do
      decorated =
        rpc_decorated
        |> Decorator.decorate(hint: hint_fun, custom_types: custom_types)
        |> put_typed_data(%{
          custom_types: custom_types,
          domains: Transformer.get_persisted(dsl_state, :manifest_domains, []),
          rpc_profile: Transformer.get_persisted(dsl_state, :rpc_profile),
          typed_channels:
            dsl_state |> Transformer.get_persisted(:typed_channels, []) |> Enum.sort()
        })
        |> AshRpc.Manifest.put_lookups()

      with :ok <- name_check(dsl_state, decorated, custom_types) do
        {:ok, persist(dsl_state, decorated, custom_types)}
      end
    end
  end

  defp persist(dsl_state, decorated, custom_types) do
    dsl_state
    |> track_type_modules(decorated, custom_types)
    |> Transformer.persist(:manifest, decorated)
    |> Transformer.persist(:resource_lookup, AshRpc.Manifest.resource_lookup(decorated))
    |> Transformer.persist(:action_lookup, AshRpc.Manifest.action_lookup(decorated))
    |> Transformer.persist(:type_lookup, AshRpc.Manifest.type_lookup(decorated))
    |> Transformer.persist(:typed_query_lookup, build_typed_query_lookup(decorated))
  end

  defp check_show_metadata(dsl_state) do
    dsl_state
    |> Transformer.get_persisted(:rpc_configs, [])
    |> VerifyRpc.check_show_metadata()
  end

  defp check_renamed_callbacks(dsl_state, manifest) do
    with {:error, message} <- AshTypescript.CustomTypes.check_renamed_callbacks(manifest),
         do: dsl_error(dsl_state, message)
  end

  defp check_alias_names(dsl_state, manifest, custom_types) do
    with {:error, message} <- AshTypescript.CustomTypes.check_alias_names(manifest, custom_types),
         do: dsl_error(dsl_state, message)
  end

  defp name_check(dsl_state, manifest, custom_types) do
    with {:error, message} <- NameCheck.check(manifest, custom_types),
         do: dsl_error(dsl_state, message, [:names])
  end

  defp dsl_error(dsl_state, message, path \\ [:custom_types]) do
    {:error,
     Spark.Error.DslError.exception(
       module: Transformer.get_persisted(dsl_state, :module),
       path: path,
       message: message
     )}
  end

  # Each type module whose `typescript_fields/0` or `composite_types/1`
  # supplied a declared custom type's fields, or whose
  # `typescript_type_alias/0` its alias, and every NewType definition in the
  # manifest gets a compile-time edge, so the manifest recompiles when it
  # changes (adding `typescript_type_alias/0` to a NewType later included).
  # Such modules must never read the manifest at compile time: it depends on
  # them.
  defp track_type_modules(dsl_state, manifest, %{declared: declared, builtin: builtin}) do
    manifest
    |> AshTypescript.CustomTypes.compile_dependencies(declared, builtin)
    |> Enum.reduce(dsl_state, fn module, dsl_state ->
      Transformer.eval(dsl_state, [], quote(do: _ = unquote(module).module_info(:md5)))
    end)
  end

  # The `custom_types` declarations and built-ins `NormalizeCustomTypes`
  # persisted, read through `Custom.declared_custom_type/2` and
  # `Custom.builtin_custom_type/2`, and the manifest module's `typed_channels:`
  # list, read through `Custom.typed_channels/1` (codegen re-runs the verifiers
  # of every listed channel, also one with no stored publication), and the
  # domains, read through `Custom.domains/1`, and the `rpc_profile:` module,
  # read through `Custom.rpc_profile/1`.
  defp put_typed_data(%Ash.Info.Manifest{} = manifest, data) do
    custom = Map.update(manifest.custom, :ash_typescript, data, &Map.merge(&1, data))
    %Ash.Info.Manifest{manifest | custom: custom}
  end

  @doc false
  # Typed-query entrypoints keyed by name (as a string), read through
  # `AshTypescript.typed_query_lookup/1`. The runtime doesn't use it: ash_rpc
  # resolves wire entrypoints from its own `custom.ash_rpc` lookups.
  def build_typed_query_lookup(%Ash.Info.Manifest{entrypoints: entrypoints}) do
    Enum.reduce(entrypoints, %{}, fn entrypoint, acc ->
      case Custom.typed_query(entrypoint) do
        nil -> acc
        typed_query -> Map.put(acc, to_string(typed_query.name), entrypoint)
      end
    end)
  end
end
