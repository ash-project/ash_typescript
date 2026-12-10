# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.TypedController.Codegen do
  @moduledoc false
  # Entry point for TypeScript path helper code generation.
  #
  # Orchestrates the generation of TypeScript path helper functions
  # from typed controller routes configured in the DSL.

  alias AshTypescript.TypeSystem.Introspection

  alias AshTypescript.TypedController.Codegen.{
    RouteConfigCollector,
    RouteRenderer,
    RouterIntrospector,
    TypescriptStatic
  }

  @mutation_methods [:post, :patch, :put, :delete]

  @doc """
  Whether a route gets a generated fetch function (in addition to its path helper).

  Only in `:full` mode: every mutation route, and GET routes that declare
  `returns` — those are JSON endpoints, whereas other GET routes typically
  render pages and are navigated to rather than fetched.

  Single source of truth for the rule — used by `RouteRenderer`,
  `collect_route_exports/1`, both manifest generators, and (with the DSL verb,
  through `fetch_function?/2`) `AshTypescript.Manifest.NameCheck`.
  """
  def fetch_function?(route_info),
    do: fetch_function?(route_info.method, route_info.route.returns)

  @doc false
  def fetch_function?(method, returns) do
    AshTypescript.typed_controller_mode() == :full and
      (method in @mutation_methods or (method == :get and returns != nil))
  end

  @doc false
  def resolve_route_infos(router, routes_config) do
    infos =
      if phoenix_router?(router) do
        RouterIntrospector.introspect(router, routes_config)
      else
        build_route_infos_without_router(routes_config)
      end

    Enum.map(infos, &attach_manifest_route/1)
  end

  # The route set came from the manifest, so the lookup always hits. The
  # manifest route supplies argument names and decorated types; the DSL route
  # (`info.route`) keeps supplying rendering-only options.
  defp attach_manifest_route(%{source_module: module, route: route} = info) do
    %AshTypescript.Manifest.Route{} =
      manifest_route = AshTypescript.Manifest.Custom.route(nil, module, route.name)

    Map.put(info, :manifest_route, manifest_route)
  end

  @doc false
  # A route's names (path helper, fetch function, input and result types,
  # schemas) come from its name and mount prefix only, so routes of different
  # controllers can generate the same ones, which the routes file would
  # declare twice.
  def validate_unique_route_names!(route_infos) do
    clashes =
      route_infos
      |> Enum.flat_map(fn info ->
        owner = "#{inspect(info.source_module)} #{inspect(info.route.name)}"
        for {name, _kind} <- collect_route_exports([info]), do: {name, owner}
      end)
      |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
      |> Enum.map(fn {name, owners} -> {name, owners |> Enum.uniq() |> Enum.sort()} end)
      |> Enum.filter(fn {_name, owners} -> length(owners) > 1 end)
      |> Enum.sort()

    if clashes != [] do
      throw(
        {:error,
         """
         Typed controller routes generate the same TypeScript names:
           - #{Enum.map_join(clashes, "\n  - ", fn {name, owners} -> "#{name}: #{Enum.join(owners, ", ")}" end)}

         A route's names come from its name, and the routes file declares each name \
         once: rename one of the routes.
         """}
      )
    end

    :ok
  end

  @doc false
  # The manifest checks a fetch function's name only when the DSL verb gives
  # the route one (`AshTypescript.Manifest.NameCheck`); codegen uses the
  # router's verb, which can give a route one the manifest never saw.
  def validate_fetch_function_names!(route_infos) do
    reserved =
      for info <- route_infos,
          fetch_function?(info),
          name = route_function_name(info),
          AshTypescript.NameValidation.check_binding_name(name, :value) != :ok,
          uniq: true,
          do:
            "#{inspect(info.source_module)} #{inspect(info.route.name)}: #{name} " <>
              "(#{info.method |> to_string() |> String.upcase()})"

    if reserved != [] do
      throw(
        {:error,
         """
         Typed controller routes get a fetch function from the router's verb whose name is a JavaScript reserved word:
           - #{Enum.join(reserved, "\n  - ")}

         Rename the routes.
         """}
      )
    end

    :ok
  end

  @doc false
  def validate_path_param_arguments!(route_infos) do
    validate_missing_arguments!(route_infos)
    validate_path_param_allow_nil!(route_infos)
  end

  # Arguments sent in the URL — path params, and every other argument of a
  # non-mutation route (its query string) — are written with `String(...)`,
  # so a map, struct, union or resource value would arrive as "[object Object]".
  # The query string may carry arrays of scalars (`name[]=` pairs); the path
  # may not.
  @doc false
  def validate_url_argument_types!(route_infos) do
    Enum.each(route_infos, fn info ->
      validate_glob_arguments!(info)
      globs = MapSet.new(Map.get(info, :glob_params, []))
      path_params = MapSet.new(info.path_params)

      invalid =
        Enum.filter(info.manifest_route.inputs, fn input ->
          in_path? = MapSet.member?(path_params, input.name)

          cond do
            MapSet.member?(globs, input.name) -> false
            in_path? -> url_unsafe?(input.type, false)
            info.method in @mutation_methods -> false
            true -> url_unsafe?(input.type, true)
          end
        end)

      if invalid != [] do
        args = Enum.map_join(invalid, ", ", &":#{&1.name}")

        throw(
          {:error,
           """
           Route :#{info.route.name} sends the arguments #{args} in its URL, but their \
           types are not scalars, so they can't be written to a path segment or query \
           string.

           Use a scalar type (or, in the query string of a GET route, an array of \
           scalars), or make the route a POST, PATCH, PUT or DELETE so the arguments \
           go in the JSON body.
           """}
        )
      end
    end)
  end

  # A glob segment (`*path`) gives its argument the rest of the path as a list
  # of segments.
  defp validate_glob_arguments!(info) do
    for glob <- Map.get(info, :glob_params, []),
        input = Enum.find(info.manifest_route.inputs, &(&1.name == glob)),
        not string_array?(input.type) do
      throw(
        {:error,
         """
         Route :#{info.route.name} has the glob segment *#{glob} in its path "#{info.path}", so its \
         argument :#{glob} takes the path's segments and must be {:array, :string}.
         """}
      )
    end
  end

  defp string_array?(type) do
    case Introspection.resolve_named_type(type) do
      %Ash.Info.Manifest.Type{kind: :array, item_type: item} ->
        Introspection.resolve_named_type(item).module == Ash.Type.String

      _ ->
        false
    end
  end

  # `arrays?`: whether an array of scalars is allowed (the query string).
  defp url_unsafe?(type, arrays?) do
    case Introspection.resolve_named_type(type) do
      %Ash.Info.Manifest.Type{kind: :array, item_type: item} ->
        not arrays? or url_unsafe?(item, false)

      resolved ->
        Introspection.structured?(resolved)
    end
  end

  # One error per route: the first mount with a missing argument, then each
  # other mount that misses one not named yet, each with its own missing
  # params. A param in every mount's path is always provided, so its suggested
  # argument is `allow_nil?: false` (what `validate_path_param_allow_nil!/1`
  # requires).
  defp validate_missing_arguments!(route_infos) do
    route_infos
    |> Enum.group_by(fn info -> {info.source_module, info.route.name} end)
    |> Enum.each(fn {_key, infos} ->
      route = hd(infos).route
      arg_names = MapSet.new(route.arguments, & &1.name)

      mounts =
        infos
        |> Enum.map(fn info ->
          {info.path, Enum.reject(info.path_params, &MapSet.member?(arg_names, &1))}
        end)
        |> Enum.reject(fn {_path, missing} -> missing == [] end)

      if mounts != [] do
        always_present =
          infos |> Enum.map(&MapSet.new(&1.path_params)) |> Enum.reduce(&MapSet.intersection/2)

        globs = infos |> Enum.flat_map(&Map.get(&1, :glob_params, [])) |> MapSet.new()
        throw_missing_arguments(route, named_mounts(mounts), always_present, globs)
      end
    end)
  end

  # The first mount, then the mounts that add a missing param not named yet.
  defp named_mounts([first | rest]) do
    {named, _seen} =
      Enum.reduce(rest, {[first], MapSet.new(elem(first, 1))}, fn {_path, missing} = mount,
                                                                  {named, seen} ->
        if Enum.all?(missing, &MapSet.member?(seen, &1)),
          do: {named, seen},
          else: {[mount | named], MapSet.union(seen, MapSet.new(missing))}
      end)

    Enum.reverse(named)
  end

  defp throw_missing_arguments(
         route,
         [{path, first_missing} | others] = mounts,
         always_present,
         globs
       ) do
    missing = mounts |> Enum.flat_map(&elem(&1, 1)) |> Enum.uniq()

    also =
      Enum.map_join(others, fn {other_path, other_missing} ->
        "It is also mounted at \"#{other_path}\" with path parameters " <>
          "#{params_list(other_missing)} that don't have matching DSL arguments.\n"
      end)

    suggestions =
      Enum.map_join(missing, "\n", fn param ->
        type = if MapSet.member?(globs, param), do: "{:array, :string}", else: ":string"

        if MapSet.member?(always_present, param),
          do: "    argument :#{param}, #{type}, allow_nil?: false",
          else: "    argument :#{param}, #{type}"
      end)

    throw(
      {:error,
       """
       Route :#{route.name} has path "#{path}" with path parameters #{params_list(first_missing)} \
       that don't have matching DSL arguments.
       #{also}
       Add the missing arguments to the route definition:

       route :#{route.name} do
       #{suggestions}
       end
       """}
    )
  end

  defp params_list(params), do: Enum.map_join(params, ", ", &":#{&1}")

  defp validate_path_param_allow_nil!(route_infos) do
    route_infos
    |> Enum.group_by(fn info -> {info.source_module, info.route.name} end)
    |> Enum.each(fn {_key, infos} ->
      route = hd(infos).route
      param_sets = Enum.map(infos, fn info -> MapSet.new(info.path_params) end)

      # Params present at EVERY mount — always provided, so allow_nil?: true is wrong
      always_present_params = Enum.reduce(param_sets, &MapSet.intersection/2)

      any_present_params = Enum.reduce(param_sets, &MapSet.union/2)

      # Params present at SOME but not ALL mounts — sometimes nil, so allow_nil?: false is wrong
      sometimes_present_params = MapSet.difference(any_present_params, always_present_params)

      validate_always_present_allow_nil!(route, always_present_params)
      validate_sometimes_present_allow_nil!(route, sometimes_present_params)
    end)
  end

  defp validate_always_present_allow_nil!(route, always_present_params) do
    invalid_args =
      Enum.filter(route.arguments, fn arg ->
        MapSet.member?(always_present_params, arg.name) and arg.allow_nil?
      end)

    if invalid_args != [] do
      suggestions =
        Enum.map_join(invalid_args, "\n", fn arg ->
          "    argument :#{arg.name}, #{inspect(arg.type)}, allow_nil?: false"
        end)

      throw(
        {:error,
         """
         Route :#{route.name} has path parameter arguments with `allow_nil?: true`, but path \
         parameters are always provided by the router and can never be nil.

         Set `allow_nil?: false` on these arguments:

         #{suggestions}
         """}
      )
    end
  end

  defp validate_sometimes_present_allow_nil!(route, sometimes_present_params) do
    invalid_args =
      Enum.filter(route.arguments, fn arg ->
        MapSet.member?(sometimes_present_params, arg.name) and not arg.allow_nil?
      end)

    if invalid_args != [] do
      suggestions =
        Enum.map_join(invalid_args, "\n", fn arg ->
          "    argument :#{arg.name}, #{inspect(arg.type)}"
        end)

      throw(
        {:error,
         """
         Route :#{route.name} has path parameter arguments with `allow_nil?: false`, but these \
         parameters are only path parameters at some mounts and will be nil at others.

         Set `allow_nil?: true` (the default) on these arguments:

         #{suggestions}
         """}
      )
    end
  end

  @doc """
  The warning codegen prints for typed controller routes the router disagrees
  with, or `nil`. The router's verb and path win; the DSL verb is declared
  intent, so a route the router mounts with another verb (a `route :x` without
  a method is `:get`), or doesn't mount at all, gets a line. Without a router
  (`nil`, or a module that isn't a Phoenix router) every helper has an empty
  path, and the warning says so once.
  """
  def route_warnings([], _router), do: nil

  def route_warnings(route_infos, router) do
    if phoenix_router?(router) do
      case Enum.flat_map(route_infos, &route_warning_lines(&1, router)) do
        [] ->
          nil

        lines ->
          Enum.join(
            ["⚠️  Typed controller routes that don't match the router:", "" | lines],
            "\n"
          ) <> "\n"
      end
    else
      "⚠️  No router is configured (config :ash_typescript, router: MyAppWeb.Router), " <>
        ~s{so every typed controller route helper is generated with an empty path ("").}
    end
  end

  defp phoenix_router?(nil), do: false

  defp phoenix_router?(router) do
    Code.ensure_loaded?(router) and function_exported?(router, :__routes__, 0)
  end

  defp route_warning_lines(%{path: nil} = info, router) do
    [
      "   • Route :#{info.route.name} of #{inspect(info.source_module)} is not mounted by " <>
        ~s{#{inspect(router)}: its helpers are generated with an empty path ("").}
    ]
  end

  defp route_warning_lines(%{method: method, route: %{method: method}}, _router), do: []

  defp route_warning_lines(info, router) do
    [
      "   • Route :#{info.route.name} of #{inspect(info.source_module)} is declared " <>
        "#{verb(info.route.method)} but #{inspect(router)} mounts it as #{verb(info.method)} " <>
        "at #{info.path}: the generated code follows the router. Make them agree."
    ]
  end

  defp verb(method), do: method |> to_string() |> String.upcase()

  defp build_route_infos_without_router(routes_config) do
    Enum.flat_map(routes_config, fn {source_module, controller_module, routes} ->
      Enum.map(routes, fn route ->
        %{
          source_module: source_module,
          controller: controller_module,
          route: route,
          path: nil,
          method: route.method,
          path_params: [],
          glob_params: [],
          scope_prefix: nil
        }
      end)
    end)
  end

  @doc """
  Generates typed controller TypeScript content for the multi-file architecture.

  Generates the routes file: path helpers, fetch functions and their
  input/result types. Shared types are imported from ash_types.ts; validation
  schemas live in the schema files.

  ## Parameters

    * `opts` - Options keyword list:
      * `:router` - Phoenix router module
      * `:import_paths` - `%{types: path}` for import resolution (types only, no Zod)
      * `:shared_type_names` - Type names exported by ash_types.ts (for the import)
      * `:base_path` - Base URL prefix (defaults to `typed_controller_base_path`)
      * `:output_file` - Output file path (defaults to `routes_output_file`)
  """
  def generate_controller_content(opts) do
    router = Keyword.get(opts, :router) || AshTypescript.router()
    import_paths = Keyword.get(opts, :import_paths, %{types: nil})
    shared_type_names = Keyword.get(opts, :shared_type_names, [])
    base_path = Keyword.get(opts, :base_path) || AshTypescript.typed_controller_base_path()
    output_file = Keyword.get(opts, :output_file) || AshTypescript.routes_output_file()

    routes_config = RouteConfigCollector.manifest_routes_config()

    if routes_config == [] do
      ""
    else
      route_infos = resolve_route_infos(router, routes_config)

      validate_path_param_arguments!(route_infos)
      validate_url_argument_types!(route_infos)
      validate_unique_route_names!(route_infos)
      validate_fetch_function_names!(route_infos)

      generate_typescript_with_imports(
        route_infos,
        import_paths,
        shared_type_names,
        base_path,
        output_file
      )
    end
  end

  @doc """
  Collects all per-route Zod schemas from typed controller routes.

  Returns a list of Zod schema strings (one per route that has non-path arguments).
  These are meant to be passed to SharedSchemaGenerator as `:additional_schemas`.
  """
  def collect_route_zod_schemas(opts) do
    collect_route_schemas(opts, &RouteRenderer.render_zod_schema/1)
  end

  @doc """
  Collects all per-route Valibot schemas from typed controller routes.

  Returns a list of Valibot schema strings (one per route that has non-path arguments).
  These are meant to be passed to SharedSchemaGenerator as `:additional_schemas`.
  """
  def collect_route_valibot_schemas(opts) do
    collect_route_schemas(opts, &RouteRenderer.render_valibot_schema/1)
  end

  defp collect_route_schemas(opts, render_fun) do
    router = Keyword.get(opts, :router) || AshTypescript.router()
    routes_config = RouteConfigCollector.manifest_routes_config()

    if routes_config == [] do
      []
    else
      route_infos = resolve_route_infos(router, routes_config)

      sorted_infos =
        Enum.sort_by(route_infos, fn info ->
          {info.scope_prefix || "", info.route.name}
        end)

      sorted_infos
      |> Enum.map(render_fun)
      |> Enum.reject(&(&1 == ""))
    end
  end

  defp generate_typescript_with_imports(
         route_infos,
         import_paths,
         shared_type_names,
         base_path,
         output_file
       ) do
    header = """
    // This file is auto-generated by AshTypescript. Do not edit manually.

    """

    has_base_path = base_path != ""
    render_opts = if has_base_path, do: [has_base_path: true], else: []

    static_code =
      if AshTypescript.typed_controller_mode() == :full do
        TypescriptStatic.generate_static_code(base_path: base_path)
      else
        if has_base_path do
          TypescriptStatic.generate_base_path_variable(base_path)
        else
          ""
        end
      end

    sorted_infos =
      route_infos
      |> Enum.sort_by(fn info -> {info.scope_prefix || "", info.route.name} end)
      |> put_see_names()

    functions =
      Enum.map_join(sorted_infos, "\n", &RouteRenderer.render_no_zod(&1, render_opts))

    path_segment_function =
      if functions =~ "pathSegment(",
        do: TypescriptStatic.generate_path_segment_function(),
        else: ""

    # Generate body first so we can scan it for which shared types to import
    body =
      [
        TypescriptStatic.generate_imports(output_file),
        static_code,
        path_segment_function,
        functions
      ]
      |> Enum.reject(&(&1 == ""))
      |> Enum.join("\n")

    shared_imports =
      AshTypescript.Codegen.ImportResolver.build_shared_type_imports(
        import_paths,
        shared_type_names,
        body
      )

    [header, shared_imports, body]
    |> Enum.reject(&(&1 == ""))
    |> Enum.join("\n")
  end

  @doc """
  Groups route infos by resolved namespace.

  Returns a map of `%{namespace => [route_info]}` where namespace is a string or nil.
  """
  def get_routes_by_namespace(opts) do
    router = Keyword.get(opts, :router) || AshTypescript.router()
    routes_config = RouteConfigCollector.manifest_routes_config()

    if routes_config == [] do
      %{}
    else
      route_infos = resolve_route_infos(router, routes_config)

      Enum.group_by(route_infos, fn info ->
        RouteConfigCollector.resolve_route_namespace(info.route, info.source_module)
      end)
    end
  end

  @doc """
  Collects all exports for a list of route infos (for namespace re-export files).

  Returns a list of `{name, kind}` tuples where kind is :value, :type, :zod_value,
  or :valibot_value.
  """
  def collect_route_exports(route_infos) do
    route_infos
    |> Enum.flat_map(fn info ->
      route = info.route
      scope_prefix = info.scope_prefix
      path_params = info.path_params
      method = info.method

      is_mutation = method in @mutation_methods

      path_param_set = MapSet.new(path_params)

      input_args =
        Enum.reject(info.manifest_route.inputs, &MapSet.member?(path_param_set, &1.name))

      path_name = route_function_name(route, scope_prefix, :path)
      exports = [{path_name, :value}]

      # Fetch functions exist per `fetch_function?/1`. The named input type
      # belongs to the mutation fetch function only — a GET fetch function takes
      # the path helper's inline `query` object. Validation schemas are rendered
      # for *any* route with non-path arguments (a GET route's query params are
      # exactly what its path helper takes), so they are exported on the same
      # terms — see `RouteRenderer.render_validation_schema/3`.
      exports =
        if fetch_function?(info) do
          action_name = route_function_name(route, scope_prefix, :action)
          exports = exports ++ [{action_name, :value}]

          if is_mutation and input_args != [] do
            input_type_name = route_input_type_name(route, scope_prefix)
            exports ++ [{input_type_name, :type}]
          else
            exports
          end
        else
          exports
        end

      exports =
        if route.returns do
          exports ++ [{route_result_type_name(route, scope_prefix), :type}]
        else
          exports
        end

      exports =
        if AshTypescript.Rpc.generate_zod_schemas?() and input_args != [] do
          exports ++ [{route_zod_schema_name(info.manifest_route, scope_prefix), :zod_value}]
        else
          exports
        end

      if AshTypescript.Rpc.generate_valibot_schemas?() and input_args != [] do
        exports ++
          [{route_valibot_schema_name(info.manifest_route, scope_prefix), :valibot_value}]
      else
        exports
      end
    end)
    |> Enum.uniq()
  end

  @doc """
  Returns the exported Zod schema name for a manifest route
  (`%AshTypescript.Manifest.Route{}`), honoring its `zod_schema_name`
  override. `formatter` defaults to the configured output formatter.

  Single source of truth for the name — used by `RouteRenderer.render_zod_schema/1`
  (the export itself), `collect_route_exports/1` (namespace re-exports), and
  both manifest generators (the advertised name), so they cannot drift.
  """
  def route_zod_schema_name(
        manifest_route,
        scope_prefix,
        formatter \\ AshTypescript.output_field_formatter()
      ) do
    manifest_route.zod_schema_name ||
      route_schema_name(
        manifest_route,
        scope_prefix,
        AshTypescript.Rpc.zod_schema_suffix(),
        formatter
      )
  end

  @doc """
  Returns the exported Valibot schema name for a manifest route
  (`%AshTypescript.Manifest.Route{}`), honoring its `valibot_schema_name`
  override. `formatter` defaults to the configured output formatter.

  Single source of truth for the name — used by `RouteRenderer.render_valibot_schema/1`
  (the export itself), `collect_route_exports/1` (namespace re-exports), and
  both manifest generators (the advertised name), so they cannot drift.
  """
  def route_valibot_schema_name(
        manifest_route,
        scope_prefix,
        formatter \\ AshTypescript.output_field_formatter()
      ) do
    manifest_route.valibot_schema_name ||
      route_schema_name(
        manifest_route,
        scope_prefix,
        AshTypescript.Rpc.valibot_schema_suffix(),
        formatter
      )
  end

  @doc """
  Returns the route's primary exported function name: its fetch function when it
  has one (see `fetch_function?/1`), otherwise its path helper. Used by both
  manifest generators.
  """
  def route_function_name(route_info) do
    kind = if fetch_function?(route_info), do: :action, else: :path

    route_function_name(route_info.route, route_info.scope_prefix, kind)
  end

  # Each route's `see` as the names of the generated functions it refers to:
  # the referenced route's fetch function, or its path helper when it has
  # none, at the mount with the same scope when it has several.
  defp put_see_names(infos) do
    Enum.map(infos, fn info ->
      source = info.manifest_route.source_module

      names =
        Enum.map(info.route.see || [], fn name ->
          targets =
            Enum.filter(
              infos,
              &(&1.manifest_route.source_module == source and &1.route.name == name)
            )

          case Enum.find(targets, &(&1.scope_prefix == info.scope_prefix)) || List.first(targets) do
            nil -> route_function_name(name, nil, :path)
            target -> route_function_name(target)
          end
        end)

      Map.put(info, :see_names, names)
    end)
  end

  @doc """
  Returns the exported name of a route's fetch function (`kind` `:action`) or
  path helper (`:path`), under `formatter`. `route_or_name` is a route name
  or anything with a `:name`. `formatter` defaults to the configured output
  formatter.

  Single source of truth for the name — used by `RouteRenderer`,
  `collect_route_exports/1` and `route_function_name/1`.
  """
  # Codegen-time names built from DSL route and action names, not request input.
  # sobelow_skip ["DOS.BinToAtom"]
  def route_function_name(
        route_or_name,
        scope_prefix,
        kind,
        formatter \\ AshTypescript.output_field_formatter()
      )
      when kind in [:action, :path] do
    name = if is_atom(route_or_name), do: route_or_name, else: route_or_name.name

    base =
      case scope_prefix do
        nil -> "#{name}"
        prefix -> "#{prefix}_#{name}"
      end

    suffix = if kind == :path, do: "_path", else: ""
    AshTypescript.FieldFormatter.format_field_name(:"#{base}#{suffix}", formatter)
  end

  @doc """
  Returns the exported input type name of a mutation route's fetch function.

  Single source of truth for the name — used by `RouteRenderer`,
  `collect_route_exports/1`, and both manifest generators.
  """
  def route_input_type_name(route, nil), do: Macro.camelize("#{route.name}_input")

  def route_input_type_name(route, scope_prefix),
    do: Macro.camelize("#{scope_prefix}_#{route.name}_input")

  @doc """
  Returns the exported result type name for a route that declares `returns`.

  Single source of truth for the name — used by `RouteRenderer` (the export and
  the action function's return type), `collect_route_exports/1`, and both
  manifest generators.
  """
  def route_result_type_name(route, nil), do: Macro.camelize("#{route.name}_result")

  def route_result_type_name(route, scope_prefix),
    do: Macro.camelize("#{scope_prefix}_#{route.name}_result")

  # Codegen-time names built from DSL route names, not request input.
  # sobelow_skip ["DOS.BinToAtom"]
  defp route_schema_name(route, scope_prefix, suffix, formatter) do
    name =
      case scope_prefix do
        nil -> :"#{route.name}#{suffix}"
        prefix -> :"#{prefix}_#{route.name}#{suffix}"
      end

    AshTypescript.FieldFormatter.format_field_name(name, formatter)
  end

  @doc """
  Generates a namespace re-export file for the given namespace and route infos.

  Used by the Orchestrator to generate namespace files with proper import paths.
  """
  def generate_controller_namespace_reexport_content(
        namespace,
        route_infos,
        routes_file_path,
        zod_file_path,
        valibot_file_path \\ nil
      ) do
    output_dir =
      AshTypescript.controller_namespace_output_dir() || Path.dirname(routes_file_path)

    namespace_file = Path.join(output_dir, "#{namespace}.ts")
    exports = collect_route_exports(route_infos)

    AshTypescript.Codegen.ImportResolver.generate_namespace_reexport_content(
      namespace,
      exports,
      namespace_file,
      routes_file_path,
      zod_file_path,
      valibot_file_path
    )
  end
end
