# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Codegen.TypeDiscovery do
  @moduledoc false
  # Discovers RPC-configured resources and builds configuration warnings.
  #
  # Type discovery and reachability analysis are handled by `Ash.Info.Manifest.Generator.Reachability`.
  # This module provides AshTypescript-specific functionality:
  #
  # - `get_rpc_resources/1` - Gets RPC-configured resources from the manifest's domains
  # - `build_rpc_warnings/3` - Builds formatted warning message for misconfigured resources
  # - `find_resources_missing_from_rpc_config/2` - Finds resources with extension but not configured
  # - `build_unlisted_typed_modules_warning/3` - Builds the warning for typed controllers and
  #   typed channels the manifest doesn't list (from the otp_app's modules)
  #
  # The resource functions take the manifest's domains (`Custom.domains/1`),
  # never the otp_app's.

  alias AshTypescript.Manifest.{Custom, TypeUses}
  alias AshTypescript.TypedChannel.Info, as: ChannelInfo
  alias AshTypescript.TypedController.Info, as: ControllerInfo

  @doc """
  Gets the resources listed in a `typescript_rpc` block of `domains`, each
  once. Codegen passes the manifest's domains (`Custom.domains/1`), never the
  otp_app's.
  """
  def get_rpc_resources(domains) when is_list(domains) do
    domains
    |> Enum.flat_map(fn domain ->
      rpc_config = AshTypescript.Rpc.Info.typescript_rpc(domain)
      Enum.map(rpc_config, fn %{resource: resource} -> resource end)
    end)
    |> Enum.uniq()
  end

  @doc """
  Finds the non-embedded resources of `domains` that carry the
  `AshTypescript.Resource` extension but are in no `typescript_rpc` block.
  """
  def find_resources_missing_from_rpc_config(domains, resource_lookup \\ nil)
      when is_list(domains) do
    rpc_resources = get_rpc_resources(domains)

    resource_lookup = resource_lookup || AshTypescript.resource_lookup()

    all_resources_with_extension =
      domains
      |> Enum.flat_map(&Ash.Domain.Info.resources/1)
      |> Enum.uniq()
      |> Enum.filter(fn resource ->
        extensions = Spark.extensions(resource)
        AshTypescript.Resource in extensions
      end)

    Enum.reject(all_resources_with_extension, fn resource ->
      is_embedded =
        case Map.get(resource_lookup, resource) do
          %Ash.Info.Manifest.Resource{embedded?: true} -> true
          _ -> false
        end

      is_embedded or resource in rpc_resources
    end)
  end

  @doc """
  The embedded resources reachable from the RPC resources and actions of
  `domains`.
  """
  def find_embedded_resources(domains) when is_list(domains) do
    action_names_by_resource =
      domains
      |> AshTypescript.Rpc.Codegen.RpcConfigCollector.get_rpc_action_entrypoint_configs()
      |> Enum.group_by(& &1.resource, & &1.action)

    entries =
      domains
      |> get_rpc_resources()
      |> Enum.map(fn resource ->
        {resource, action_names_by_resource |> Map.get(resource, []) |> Enum.uniq()}
      end)

    {reachable_resources, _} =
      Ash.Info.Manifest.Generator.Reachability.find_reachable(entries)

    Enum.filter(reachable_resources, fn resource ->
      Ash.Resource.Info.resource?(resource) and Ash.Resource.Info.embedded?(resource)
    end)
  end

  @doc """
  The Ash resources an entrypoint input of `manifest` (an argument or an
  accepted attribute) takes as a struct value, at any depth of the input's
  type: array items, map and struct fields, tuple elements, union members and
  named types (NewTypes). Each gets an input schema.

  The walk is the one ash_rpc's decorator makes for the resources it gives
  input names (`struct_input_resources`): it doesn't descend into the
  attributes of a struct or embedded resource, so a struct resource held only
  by another struct resource's attribute gets no names at runtime and no
  input schema here (ash_rpc handoff X05).
  """
  def find_struct_argument_resources(%Ash.Info.Manifest{} = manifest) do
    positions = TypeUses.positions(manifest)

    accepted =
      for entrypoint <- manifest.entrypoints,
          name <- TypeUses.accepted_attributes(entrypoint.resource, entrypoint.action.name),
          into: MapSet.new(),
          do: {entrypoint.resource, name}

    definitions =
      for {{:type, module}, _path, type} <- positions,
          reduce: %{},
          do: (acc -> Map.update(acc, module, [type], &[type | &1]))

    inputs = for {owner, _path, type} <- positions, input?(owner, accepted), do: type

    resources = collect_struct_resources(inputs, definitions, MapSet.new())

    lookup = AshRpc.Manifest.resource_lookup(manifest)

    resources
    |> Enum.uniq()
    |> Enum.reject(&match?(%Ash.Info.Manifest.Resource{embedded?: true}, Map.get(lookup, &1)))
  end

  defp input?({:action_argument, _name, _action, _resource, _rpc_names}, _accepted), do: true

  defp input?({:field, :attribute, name, resource}, accepted),
    do: MapSet.member?(accepted, {resource, name})

  defp input?(_owner, _accepted), do: false

  # The resources of `nodes` (each node with its nested ones, as positions
  # list them), following named types into their definitions once.
  defp collect_struct_resources(nodes, definitions, visited) do
    {found, refs} = Enum.reduce(nodes, {[], []}, &struct_step/2)

    case refs |> Enum.uniq() |> Enum.reject(&MapSet.member?(visited, &1)) do
      [] ->
        found

      modules ->
        next = Enum.flat_map(modules, &Map.get(definitions, &1, []))
        found ++ collect_struct_resources(next, definitions, Enum.into(modules, visited))
    end
  end

  defp struct_step(
         %Ash.Info.Manifest.Type{kind: :resource, resource_module: module},
         {found, refs}
       )
       when is_atom(module) and not is_nil(module),
       do: {[module | found], refs}

  defp struct_step(%Ash.Info.Manifest.Type{kind: :type_ref, module: module}, {found, refs}),
    do: {found, [module | refs]}

  defp struct_step(_type, acc), do: acc

  @doc """
  Builds a formatted warning message for resources that may be misconfigured.

  `domains` are the manifest's (`Custom.domains/1`). The 1-arity version
  reads the resource lookup of the configured manifest; the 3-arity version
  accepts pre-computed `resource_lookup` and `rpc_resources`.

  Returns a formatted warning string, or nil if no warnings are needed.
  """
  def build_rpc_warnings(domains) when is_list(domains) do
    rpc_resources = get_rpc_resources(domains)
    build_rpc_warnings(domains, AshTypescript.resource_lookup(), rpc_resources)
  end

  def build_rpc_warnings(domains, resource_lookup, rpc_resources) when is_list(domains) do
    warnings = []

    warnings =
      if AshTypescript.warn_on_missing_rpc_config?() do
        missing_resources = find_resources_missing_from_rpc_config(domains, resource_lookup)

        if missing_resources != [] do
          [build_missing_config_warning(domains, missing_resources) | warnings]
        else
          warnings
        end
      else
        warnings
      end

    warnings =
      if AshTypescript.warn_on_non_rpc_references?() do
        non_rpc_resources =
          find_non_rpc_referenced_resources(resource_lookup, rpc_resources)

        if non_rpc_resources != [] do
          [build_non_rpc_references_warning(non_rpc_resources) | warnings]
        else
          warnings
        end
      else
        warnings
      end

    case warnings do
      [] -> nil
      parts -> Enum.join(Enum.reverse(parts), "\n\n")
    end
  end

  @doc """
  Builds the warning for typed controllers and typed channels that the manifest
  doesn't list.

  Reports every module in `modules` (defaults to `Application.spec(otp_app,
  :modules)`) that uses `AshTypescript.TypedController` and declares routes,
  but has no routes in the manifest, or uses `AshTypescript.TypedChannel`
  and declares publications but isn't in the manifest's `typed_channels:`
  list (`AshTypescript.Manifest.Custom.typed_channels/1`; a listed channel
  none of whose events exists fails codegen instead). `source` is a
  manifest module or `%Ash.Info.Manifest{}`; `nil` reads the configured
  manifest and honours `AshTypescript.with_manifest/2`.

  Returns a formatted warning string, or nil when every typed module is listed
  or `warn_on_unlisted_typed_modules` is `false`.
  """
  @spec build_unlisted_typed_modules_warning(atom(), [module()] | nil, term()) ::
          String.t() | nil
  def build_unlisted_typed_modules_warning(otp_app, modules \\ nil, source \\ nil) do
    if AshTypescript.warn_on_unlisted_typed_modules?() do
      modules = modules || Application.spec(otp_app, :modules) || []

      case find_unlisted_typed_modules(modules, source) do
        {[], []} ->
          nil

        {controllers, channels} ->
          build_unlisted_typed_modules_message(otp_app, controllers, channels)
      end
    end
  end

  # Returns `{unlisted_controllers, unlisted_channels}`, both sorted.
  defp find_unlisted_typed_modules(modules, source) do
    listed_controllers = source |> Custom.routes() |> MapSet.new(& &1.source_module)
    listed_channels = source |> Custom.typed_channels() |> MapSet.new()

    {unlisted(modules, &declares_routes?/1, listed_controllers),
     unlisted(modules, &declares_publications?/1, listed_channels)}
  end

  defp unlisted(modules, typed?, listed) do
    modules
    |> Enum.filter(&(typed?.(&1) and not MapSet.member?(listed, &1)))
    |> Enum.sort_by(&inspect/1)
  end

  # A typed module that declares nothing generates nothing, listed or not.
  defp declares_routes?(module) do
    Spark.Dsl.is?(module, AshTypescript.TypedController) and
      ControllerInfo.typed_controller(module) != []
  end

  defp declares_publications?(module) do
    Spark.Dsl.is?(module, AshTypescript.TypedChannel) and
      Enum.any?(ChannelInfo.typed_channel(module), &(&1.publications != []))
  end

  # Derives non-RPC referenced resources from the spec, with one-hop
  # attribution. Any non-embedded resource in the spec that isn't an RPC
  # resource was discovered through reachability (i.e., referenced by an RPC
  # resource, directly or through other reachable resources). Returns
  # `{module, referencer_descriptions}` tuples so the warning can say where
  # each reference lives.
  defp find_non_rpc_referenced_resources(resource_lookup, rpc_resources) do
    rpc_set = MapSet.new(rpc_resources)

    warned =
      resource_lookup
      |> Map.values()
      |> Enum.reject(fn r -> r.embedded? or MapSet.member?(rpc_set, r.module) end)
      |> Enum.map(& &1.module)

    case warned do
      [] ->
        []

      _ ->
        references = collect_references(resource_lookup, MapSet.new(warned))

        warned
        |> Enum.sort_by(&inspect/1)
        |> Enum.map(fn module -> {module, Map.get(references, module, [])} end)
    end
  end

  # One hop of attribution: scans every resource in the lookup (RPC-configured,
  # reachable, and embedded alike) for relationships and field types that
  # reference a warned module. References buried behind named types
  # (`:type_ref`) are not chased — those modules still get warned about, just
  # without a "Referenced by" listing.
  defp collect_references(resource_lookup, warned_set) do
    resource_lookup
    |> Map.values()
    |> Enum.flat_map(fn resource ->
      relationship_refs =
        resource.relationships
        |> Map.values()
        |> Enum.filter(&MapSet.member?(warned_set, &1.destination))
        |> Enum.map(fn rel ->
          {rel.destination, "#{inspect(resource.module)} (relationship :#{rel.name})"}
        end)

      field_refs =
        resource
        |> Ash.Info.Manifest.Resource.all_fields()
        |> Enum.flat_map(fn field ->
          field.type
          |> referenced_warned_modules(warned_set)
          |> Enum.map(fn destination ->
            {destination, "#{inspect(resource.module)} (field :#{field.name})"}
          end)
        end)

      relationship_refs ++ field_refs
    end)
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
    |> Map.new(fn {module, refs} -> {module, refs |> Enum.uniq() |> Enum.sort()} end)
  end

  # Walks a field's type tree for references to warned resource modules.
  defp referenced_warned_modules(%Ash.Info.Manifest.Type{kind: kind} = type, warned_set)
       when kind in [:resource, :embedded_resource] do
    destination = type.resource_module || type.module
    if MapSet.member?(warned_set, destination), do: [destination], else: []
  end

  defp referenced_warned_modules(
         %Ash.Info.Manifest.Type{kind: :array, item_type: item},
         warned_set
       ) do
    referenced_warned_modules(item, warned_set)
  end

  defp referenced_warned_modules(
         %Ash.Info.Manifest.Type{kind: :union, members: members},
         warned_set
       )
       when is_list(members) do
    Enum.flat_map(members, fn %{type: type} -> referenced_warned_modules(type, warned_set) end)
  end

  defp referenced_warned_modules(%Ash.Info.Manifest.Type{kind: kind, fields: fields}, warned_set)
       when kind in [:map, :keyword, :tuple, :struct] and is_list(fields) do
    Enum.flat_map(fields, fn %{type: type} -> referenced_warned_modules(type, warned_set) end)
  end

  defp referenced_warned_modules(_type, _warned_set), do: []

  # ─────────────────────────────────────────────────────────────────
  # Private: Warning message builders
  # ─────────────────────────────────────────────────────────────────

  defp build_missing_config_warning(domains, missing_resources) do
    lines = [
      "⚠️  Found resources with AshTypescript.Resource extension",
      "   but not listed in any domain's typescript_rpc block:",
      ""
    ]

    resource_lines =
      missing_resources
      |> Enum.map(fn resource -> "   • #{inspect(resource)}" end)

    explanation_lines = [
      "",
      "   These resources will not have TypeScript types generated.",
      "   To fix this, add them to a domain's typescript_rpc block:",
      ""
    ]

    example_lines = build_example_config(domains, missing_resources)

    (lines ++ resource_lines ++ explanation_lines ++ example_lines)
    |> Enum.join("\n")
  end

  defp build_example_config(domains, missing_resources) do
    if example_domain = List.first(domains) do
      domain_name = inspect(example_domain)
      example_resource = missing_resources |> List.first() |> inspect()

      [
        "   defmodule #{domain_name} do",
        "     use Ash.Domain, extensions: [AshTypescript.Rpc]",
        "",
        "     typescript_rpc do",
        "       resource #{example_resource}",
        "     end",
        "   end"
      ]
    else
      []
    end
  end

  defp build_non_rpc_references_warning(non_rpc_resources) do
    lines = [
      "⚠️  Found non-RPC resources referenced by RPC resources:",
      ""
    ]

    resource_lines =
      non_rpc_resources
      |> Enum.flat_map(fn
        {resource, []} ->
          ["   • #{inspect(resource)}", ""]

        {resource, referencers} ->
          ["   • #{inspect(resource)}", "     Referenced by:"] ++
            Enum.map(referencers, &"       - #{&1}") ++ [""]
      end)

    explanation_lines = [
      "   These resources are referenced in attributes, calculations, aggregates,",
      "   or relationships of RPC resources (directly, or through other resources",
      "   they reach), but are not themselves configured as RPC resources.",
      "   They will NOT have TypeScript types or RPC functions generated.",
      "",
      "   If these resources should be accessible via RPC, add them to a domain's",
      "   typescript_rpc block. Otherwise, you can ignore this warning."
    ]

    (lines ++ resource_lines ++ explanation_lines)
    |> Enum.join("\n")
  end

  defp build_unlisted_typed_modules_message(otp_app, controllers, channels) do
    header = [
      "⚠️  Found typed controllers or typed channels not listed in the manifest:",
      ""
    ]

    module_lines =
      Enum.map(controllers, &"   • #{inspect(&1)} (typed controller)") ++
        Enum.map(channels, &"   • #{inspect(&1)} (typed channel)")

    explanation_lines = [
      "",
      "   Codegen generates no TypeScript for these modules. At runtime an unlisted",
      "   typed controller responds with a 500, and an unlisted typed channel pushes",
      "   unformatted payloads. To fix this, add them to the manifest module's",
      "   `typed_controllers:` / `typed_channels:` option and recompile:",
      ""
    ]

    manifest_name =
      case Application.get_env(:ash_typescript, :manifest) do
        nil -> "MyApp.AshTypescriptManifest"
        module -> inspect(module)
      end

    option_lines =
      [typed_controllers: controllers, typed_channels: channels]
      |> Enum.reject(fn {_key, modules} -> modules == [] end)
      |> Enum.map(fn {key, modules} ->
        "       #{key}: [#{Enum.map_join(modules, ", ", &inspect/1)}]"
      end)

    example_lines =
      [
        "   defmodule #{manifest_name} do",
        "     use AshTypescript.Manifest,",
        "       otp_app: #{inspect(otp_app)},"
      ] ++
        add_trailing_commas(option_lines) ++
        ["   end"]

    Enum.join(header ++ module_lines ++ explanation_lines ++ example_lines, "\n")
  end

  defp add_trailing_commas(lines) do
    {last, rest} = List.pop_at(lines, -1)
    Enum.map(rest, &(&1 <> ",")) ++ [last]
  end
end
