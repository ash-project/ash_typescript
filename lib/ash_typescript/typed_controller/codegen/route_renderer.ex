# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.TypedController.Codegen.RouteRenderer do
  @moduledoc false
  # Generates TypeScript functions for typed controller routes.
  #
  # - Every route generates a path helper function.
  # - Mutation routes (POST/PATCH/PUT/DELETE) generate typed action functions
  #   with input types derived from route arguments.
  # - Routes declaring `returns` get an exported result type; their action
  #   functions resolve to a `TypedControllerResponse` typed by it. GET routes
  #   declaring `returns` also get a fetch function (see `Codegen.fetch_function?/1`).
  #
  # Argument names and types come from the manifest route
  # (`route_info.manifest_route`): each `RouteArgument`'s `client_name` and
  # decorated `type`, so generated names match what the runtime resolves. The
  # router supplies paths, methods and path params; the DSL route
  # (`route_info.route`) supplies rendering-only options.

  import AshTypescript.Helpers, only: [format_output_field: 1]
  import AshTypescript.Codegen.TypeMapper, only: [get_ts_input_type: 1]

  alias AshTypescript.Codegen.SchemaCore
  alias AshTypescript.Codegen.TypeMapper
  alias AshTypescript.Codegen.ValibotSchemaGenerator
  alias AshTypescript.Codegen.ZodSchemaGenerator
  alias AshTypescript.Manifest.RouteArgument
  alias AshTypescript.NameValidation
  alias AshTypescript.TypedController.Codegen

  @mutation_methods [:post, :patch, :put, :delete]

  @doc """
  Renders TypeScript code for a single route without Zod schema (Zod schemas
  live in ash_zod.ts, see `render_zod_schema/1`).

  ## Options

    * `:has_base_path` - When true, prefixes all URL expressions with `${_basePath}`
  """
  def render_no_zod(route_info, opts) do
    fetch_function =
      cond do
        not Codegen.fetch_function?(route_info) -> ""
        route_info.method in @mutation_methods -> render_action_function(route_info, opts)
        true -> render_get_fetch_function(route_info)
      end

    [render_result_type(route_info), render_path_helper(route_info, opts), fetch_function]
    |> Enum.reject(&(&1 == ""))
    |> Enum.join("\n")
  end

  # Rendered for every route that declares `returns` — GET routes included, so
  # callers fetching a path helper's URL themselves can type the body too.
  defp render_result_type(%{manifest_route: %{returns: nil}}), do: ""

  defp render_result_type(%{
         route: route,
         manifest_route: manifest_route,
         scope_prefix: scope_prefix
       }) do
    type_name = Codegen.route_result_type_name(route, scope_prefix)
    ts_type = TypeMapper.map_route_result_type(manifest_route.returns)

    """
    /**
     * Response body of #{format_output_field(route.name)}
     */
    export type #{type_name} = #{ts_type};
    """
  end

  defp render_path_helper(route_info, opts) do
    %{
      route: route,
      path: path,
      method: method,
      path_params: path_params,
      scope_prefix: scope_prefix
    } = route_info

    has_base_path = Keyword.get(opts, :has_base_path, false)
    function_name = Codegen.route_function_name(route, scope_prefix, :path)
    style = AshTypescript.typed_controller_path_params_style()

    path_param_args = build_path_param_args(route_info, path_params, style)

    is_mutation = method in @mutation_methods
    query_args = if is_mutation, do: [], else: non_path_inputs(route_info)

    {query_param, query_body_lines} = build_query_param_and_body(query_args)

    all_params =
      path_param_args ++
        if(query_param, do: [query_param], else: [])

    params = Enum.join(all_params, ", ")
    jsdoc = build_jsdoc(route_info, path)

    use_path_prefix = style == :object and path_params != []

    if query_args == [] do
      url_expr = build_url_template(route_info, path, path_params, use_path_prefix, has_base_path)

      """
      #{jsdoc}
      export function #{function_name}(#{params}): string {
        return #{url_expr};
      }
      """
    else
      url_expr =
        build_url_template_to_variable(
          route_info,
          path,
          path_params,
          use_path_prefix,
          has_base_path
        )

      body = Enum.join(query_body_lines, "\n")

      """
      #{jsdoc}
      export function #{function_name}(#{params}): string {
        #{url_expr}
      #{body}
        const qs = searchParams.toString();
        return qs ? `${base}?${qs}` : base;
      }
      """
    end
  end

  # Every path param has a route argument (`Codegen` raises otherwise before
  # rendering), so its type and name are the manifest route input's.
  defp get_path_param_type(route_info, param),
    do: route_info |> manifest_input(param) |> input_ts_type()

  defp manifest_input(route_info, name),
    do: Enum.find(route_info.manifest_route.inputs, &(&1.name == name))

  # The manifest route's arguments that are not router path params
  defp non_path_inputs(%{manifest_route: manifest_route, path_params: path_params}) do
    path_param_set = MapSet.new(path_params)
    Enum.reject(manifest_route.inputs, &MapSet.member?(path_param_set, &1.name))
  end

  defp input_ts_type(input), do: get_ts_input_type(%{type: input.type, constraints: []})

  defp build_query_param_and_body([]), do: {nil, []}

  defp build_query_param_and_body(query_inputs) do
    any_required = Enum.any?(query_inputs, &RouteArgument.required?/1)
    optional_marker = if any_required, do: "", else: "?"

    fields =
      Enum.map_join(query_inputs, "; ", fn input ->
        base_type = input_ts_type(input)

        ts_type =
          if RouteArgument.query_nullable?(input),
            do: "#{base_type} | null",
            else: base_type

        if RouteArgument.required?(input) do
          "#{input.client_name}: #{ts_type}"
        else
          "#{input.client_name}?: #{ts_type} | undefined"
        end
      end)

    param = "query#{optional_marker}: { #{fields} }"

    body_lines =
      ["  const searchParams = new URLSearchParams();"] ++
        Enum.map(query_inputs, fn input ->
          field = input.client_name
          required = RouteArgument.required?(input)

          # Array arguments append one `name[]=` pair per element — Plug's query
          # parser needs that to rebuild a list. `String(array)` would collapse
          # the whole thing into one comma-joined value. An empty array is a
          # bare `name=`, which the request handler reads as `[]`.
          {set, guarded} =
            if input.type.kind == :array do
              set =
                ~s|if (query.#{field}.length === 0) searchParams.set("#{field}", ""); | <>
                  ~s|else query.#{field}.forEach((v) => searchParams.append("#{field}[]", String(v)));|

              {set, "{ #{set} }"}
            else
              set = "searchParams.set(\"#{field}\", String(query.#{field}));"
              {set, set}
            end

          if required do
            "  #{set}"
          else
            "  if (query?.#{field} !== undefined && query?.#{field} !== null) #{guarded}"
          end
        end)

    {param, body_lines}
  end

  defp render_action_function(route_info, opts) do
    %{
      route: route,
      path: path,
      method: method,
      path_params: path_params,
      scope_prefix: scope_prefix
    } = route_info

    has_base_path = Keyword.get(opts, :has_base_path, false)
    function_name = Codegen.route_function_name(route, scope_prefix, :action)
    method_upper = method |> to_string() |> String.upcase()

    input_fields = build_input_fields(route_info)
    has_input = input_fields != []
    style = AshTypescript.typed_controller_path_params_style()

    input_type_def =
      if has_input do
        type_name = Codegen.route_input_type_name(route, scope_prefix)
        build_input_type_definition(type_name, input_fields) <> "\n"
      else
        ""
      end

    path_param = build_path_param_args(route_info, path_params, style)

    input_param =
      if has_input do
        type_name = Codegen.route_input_type_name(route, scope_prefix)
        [format_output_field(:input) <> ": " <> type_name]
      else
        []
      end

    config_param = [
      format_output_field(:config) <> "?: TypedControllerConfig"
    ]

    all_params = path_param ++ input_param ++ config_param
    params = Enum.join(all_params, ", ")

    use_path_prefix = style == :object and path_params != []
    url_expr = build_url_template(route_info, path, path_params, use_path_prefix, has_base_path)
    jsdoc = build_action_jsdoc(route_info, method_upper, path)

    body_arg =
      if has_input do
        "JSON.stringify(#{format_output_field(:input)})"
      else
        "undefined"
      end

    config_var = format_output_field(:config)
    action_name_str = format_output_field(route.name)

    {return_type, default_headers_arg} = response_typing(route, scope_prefix)

    input_type_def <>
      """
      #{jsdoc}
      export async function #{function_name}(#{params}): Promise<#{return_type}> {
        return executeTypedControllerRequest(#{url_expr}, "#{method_upper}", "#{action_name_str}", #{body_arg}, #{config_var}#{default_headers_arg});
      }
      """
  end

  # GET routes declaring `returns` are JSON endpoints, so they get a fetch
  # function too. It takes the path helper's parameters and calls the helper
  # for the URL, keeping path/query serialization and the base path in one place.
  defp render_get_fetch_function(route_info) do
    %{route: route, path: path, path_params: path_params, scope_prefix: scope_prefix} =
      route_info

    style = AshTypescript.typed_controller_path_params_style()
    path_param_args = build_path_param_args(route_info, path_params, style)
    {query_param, _body_lines} = build_query_param_and_body(non_path_inputs(route_info))

    path_helper_args =
      case {style, path_params} do
        {_, []} -> []
        {:object, _} -> [format_output_field(:path)]
        {:args, _} -> Enum.map(path_params, &path_param_local(route_info, &1))
      end ++ if(query_param, do: ["query"], else: [])

    config_var = format_output_field(:config)

    params =
      Enum.join(
        path_param_args ++ List.wrap(query_param) ++ ["#{config_var}?: TypedControllerConfig"],
        ", "
      )

    function_name = Codegen.route_function_name(route, scope_prefix, :action)
    path_helper_name = Codegen.route_function_name(route, scope_prefix, :path)
    url_expr = "#{path_helper_name}(#{Enum.join(path_helper_args, ", ")})"
    {return_type, default_headers_arg} = response_typing(route, scope_prefix)

    """
    #{build_action_jsdoc(route_info, "GET", path)}
    export async function #{function_name}(#{params}): Promise<#{return_type}> {
      return executeTypedControllerRequest(#{url_expr}, "GET", "#{format_output_field(route.name)}", undefined, #{config_var}#{default_headers_arg});
    }
    """
  end

  # Fetch function return type and trailing `defaultHeaders` argument. A declared
  # `returns` means the route responds with JSON, so ask for it — as default
  # headers, so `config.headers` can still override it.
  defp response_typing(%{returns: nil}, _scope_prefix), do: {"Response", ""}

  defp response_typing(route, scope_prefix) do
    {"TypedControllerResponse<#{Codegen.route_result_type_name(route, scope_prefix)}>",
     ~s[, { Accept: "application/json" }]}
  end

  @doc """
  Renders the Zod schema for a route's input.

  Returns an empty string for routes without non-path arguments,
  or when Zod schema generation is disabled.
  """
  def render_zod_schema(route_info) do
    if AshTypescript.Rpc.generate_zod_schemas?() do
      schema_name =
        AshTypescript.TypedController.Codegen.route_zod_schema_name(
          route_info.manifest_route,
          route_info.scope_prefix
        )

      render_validation_schema(route_info, ZodSchemaGenerator, schema_name)
    else
      ""
    end
  end

  @doc """
  Renders the Valibot schema for a route's input.

  Returns an empty string for routes without non-path arguments,
  or when Valibot schema generation is disabled.
  """
  def render_valibot_schema(route_info) do
    if AshTypescript.Rpc.generate_valibot_schemas?() do
      schema_name =
        AshTypescript.TypedController.Codegen.route_valibot_schema_name(
          route_info.manifest_route,
          route_info.scope_prefix
        )

      render_validation_schema(route_info, ValibotSchemaGenerator, schema_name)
    else
      ""
    end
  end

  defp render_validation_schema(route_info, formatter, schema_name) do
    inputs = non_path_inputs(route_info)

    if inputs == [] do
      ""
    else
      field_lines =
        Enum.map_join(inputs, "\n", fn input ->
          # The manifest type carries the constraints FoldArgumentConstraints
          # folded in, so this composes through the same path as RPC inputs.
          {name, schema_type} =
            SchemaCore.compose_input_field(
              formatter,
              input.client_name,
              %{type: input.type},
              input.allow_nil?,
              not RouteArgument.required?(input)
            )

          "  #{name}: #{schema_type},"
        end)

      """
      export const #{schema_name} = #{formatter.library_prefix()}.object({
      #{field_lines}
      });
      """
    end
  end

  defp build_input_fields(route_info) do
    route_info
    |> non_path_inputs()
    |> Enum.map(fn input ->
      optional = not RouteArgument.required?(input)
      base_type = input_ts_type(input)
      ts_type = if input.allow_nil?, do: "#{base_type} | null", else: base_type
      {input.client_name, ts_type, optional}
    end)
  end

  defp build_input_type_definition(type_name, fields) do
    field_defs =
      Enum.map_join(fields, "\n", fn {name, ts_type, optional} ->
        if optional do
          "  #{name}?: #{ts_type} | undefined;"
        else
          "  #{name}: #{ts_type};"
        end
      end)

    "export type #{type_name} = {\n#{field_defs}\n};"
  end

  defp build_path_param_args(_route_info, [], _style), do: []

  defp build_path_param_args(route_info, path_params, :object) do
    path_fields =
      Enum.map_join(path_params, ", ", fn param ->
        ts_type = get_path_param_type(route_info, param)
        "#{path_param_name(route_info, param)}: #{ts_type}"
      end)

    [format_output_field(:path) <> ": { " <> path_fields <> " }"]
  end

  defp build_path_param_args(route_info, path_params, :args) do
    Enum.map(path_params, fn param ->
      ts_type = get_path_param_type(route_info, param)
      "#{path_param_local(route_info, param)}: #{ts_type}"
    end)
  end

  # A positional path param's local name: its client name, or, when that is a
  # JavaScript reserved word a parameter can't be named (`new`), the name
  # plus `Param`. Positional names aren't API, so this is safe to change.
  defp path_param_local(route_info, param) do
    name = path_param_name(route_info, param)
    if NameValidation.reserved_word?(name), do: name <> "Param", else: name
  end

  defp path_param_name(route_info, param), do: manifest_input(route_info, param).client_name

  defp build_url_template(_route_info, nil, _path_params, _use_path_prefix, _has_base_path),
    do: "\"\""

  defp build_url_template(_route_info, path, [], _use_path_prefix, false), do: "\"#{path}\""

  defp build_url_template(_route_info, path, [], _use_path_prefix, true),
    do: "`${_basePath}#{path}`"

  defp build_url_template(route_info, path, path_params, use_path_prefix, has_base_path) do
    template = interpolate_path(route_info, path, path_params, use_path_prefix)

    prefix = if has_base_path, do: "${_basePath}", else: ""
    "`#{prefix}#{template}`"
  end

  defp build_url_template_to_variable(
         _route_info,
         nil,
         _path_params,
         _use_path_prefix,
         _has_base_path
       ),
       do: "const base = \"\";"

  defp build_url_template_to_variable(_route_info, path, [], _use_path_prefix, false),
    do: "const base = \"#{path}\";"

  defp build_url_template_to_variable(_route_info, path, [], _use_path_prefix, true),
    do: "const base = `${_basePath}#{path}`;"

  defp build_url_template_to_variable(
         route_info,
         path,
         path_params,
         use_path_prefix,
         has_base_path
       ) do
    template = interpolate_path(route_info, path, path_params, use_path_prefix)

    prefix = if has_base_path, do: "${_basePath}", else: ""
    "const base = `#{prefix}#{template}`;"
  end

  # Each `:param` (and glob `*param`) replaced by its own param, segment by
  # segment and in one pass per segment, so a param whose name extends
  # another's (`:team`, `:team_member`) stays whole.
  defp interpolate_path(route_info, path, path_params, use_path_prefix) do
    params = Map.new(path_params, &{to_string(&1), &1})

    path
    |> String.split("/")
    |> Enum.map_join("/", fn segment ->
      whole? = Regex.match?(~r/\A[:*]\w+\z/, segment)

      Regex.replace(~r/([:*])(\w+)/, segment, fn whole, kind, name ->
        case Map.fetch(params, name) do
          {:ok, param} ->
            path_param_interpolation(route_info, param, use_path_prefix, kind, whole?)

          :error ->
            whole
        end
      end)
    end)
  end

  # Path-param values are always encoded, so a "/" in a value can't add a
  # segment (or, leading, make a protocol-relative URL that sends the request
  # and its credentialed headers to another host). A param that is its whole
  # segment goes through the routes file's `pathSegment`, which also refuses
  # "", "." and "..": URL parsing removes dot segments (%2E and %2E%2E too, so
  # no encoding helps) and Plug drops empty ones, so each would send the
  # request to another path. A param after a prefix (`v:version`) can't make
  # such a segment and keeps encodeURIComponent. A glob param (`*path`) is a
  # list of segments, each through `pathSegment`.
  defp path_param_interpolation(route_info, param, use_path_prefix, kind, whole?) do
    name = path_param_name(route_info, param)

    var =
      if use_path_prefix,
        do: "#{format_output_field(:path)}.#{name}",
        else: path_param_local(route_info, param)

    case {kind, whole?} do
      {":", true} -> ~s[${pathSegment("#{name}", #{var})}]
      {":", false} -> "${encodeURIComponent(#{var})}"
      {"*", _} -> ~s[${#{var}.map((segment) => pathSegment("#{name}", segment)).join("/")}]
    end
  end

  defp build_jsdoc(%{route: route} = route_info, path) do
    lines = ["/**"]

    lines =
      if route.description do
        lines ++ [" * #{route.description}"]
      else
        lines ++ [" * Path helper for #{path || ""}"]
      end

    lines = maybe_add_deprecated(lines, route)
    lines = maybe_add_see_tags(lines, route_info)
    lines = lines ++ [" */"]
    Enum.join(lines, "\n")
  end

  defp build_action_jsdoc(%{route: route} = route_info, method_upper, path) do
    lines = ["/**"]

    lines =
      if route.description do
        lines ++ [" * #{route.description}"]
      else
        lines ++ [" * #{method_upper} #{path || ""}"]
      end

    lines = maybe_add_deprecated(lines, route)
    lines = maybe_add_see_tags(lines, route_info)
    lines = lines ++ [" */"]
    Enum.join(lines, "\n")
  end

  defp maybe_add_deprecated(lines, route) do
    if route.deprecated do
      deprecation_msg =
        if is_binary(route.deprecated),
          do: route.deprecated,
          else: "This route is deprecated"

      lines ++ [" * @deprecated #{deprecation_msg}"]
    else
      lines
    end
  end

  # `see_names` holds the generated function of each route in the route's
  # `see` (`Codegen.put_see_names/1`).
  defp maybe_add_see_tags(lines, route_info) do
    lines ++ Enum.map(Map.get(route_info, :see_names, []), &" * @see #{&1}")
  end
end
