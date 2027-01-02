# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.TypedController.RequestHandler do
  @moduledoc """
  Handles request lifecycle for typed controller routes.

  The route's shape comes from the decorated manifest
  (`AshTypescript.Manifest.Custom.route/3`), so the typed controller module
  must be listed in the manifest module's `typed_controllers:` option. Casting
  data (type, constraints, `default`) comes from the DSL route: a literal
  `default` was cast when the controller compiled, a function or `{m, f, a}`
  default is called and cast per request.

  Request keys are resolved per source, never from the merged params:

    * `conn.path_params` keys by router segment name (`path_input_names`)
    * `conn.query_params` and `conn.body_params` keys by the argument's client
      name (`client_input_names`)

  Phoenix reserved keys (`_format`, `action`, `controller`), `_`-prefixed keys
  (`dropped_key?/1`; an argument named by one fails the manifest compile)
  and keys matching no argument (another casing, an undeclared name, a segment
  name outside the path) are dropped. An argument reached by more than one key
  or source is rejected as `ambiguous_param`.

  Each value is then formatted with `AshRpc.ValueFormatter.format_input/3`:
  nested keys must be client names of their decorated type, and each miss is
  an `unknown_input` error whose `path` starts with the argument's client
  name. Finally the value is cast with `Ash.Type.cast_input/3` and
  `Ash.Type.apply_constraints/3`, and `allow_nil?` / `default` are applied.

  Only declared arguments are passed to the handler (inline fn/2 or a module
  implementing `AshTypescript.TypedController.Route`). Errors are collected
  across all arguments; if there are any, a single 422 is returned without
  invoking the handler.

  ## Error Shape

  Errors use the same shape as RPC errors (`AshRpc.Error`), so a
  client can handle both with one code path. The argument is named by its
  client name:

      %{
        type: "required",
        message: "is required",
        short_message: "Required field",
        vars: %{field: "userId"},
        fields: ["userId"],
        path: []
      }

  `message` keeps its `%{var}` placeholders and `vars` carries the values, as
  in RPC — interpolation is left to the client. All keys are run through the
  configured `output_field_formatter` before being sent.

  A raised exception is answered with `Plug.Exception.status/1`. Below 500 the
  error's `type` is named after the status (`"not_found"`) and its message is
  the status's reason phrase. A 500 (any other exception, or a handler that
  doesn't return a `%Plug.Conn{}`) has one `internal_error` with the message
  "Internal server error", and the exception is reraised once the response is
  sent, so the app's error reporting (`Plug.ErrorHandler`, Phoenix,
  `Sentry.PlugCapture`) sees it. It isn't logged here: whatever catches it logs
  it. An argument whose type returns an exception as its error is an
  `invalid_argument` that "is invalid". With
  `config :ash_typescript, typed_controller_show_raised_errors: true`, all three
  send the exception's message instead. Every error passes through
  `typed_controller_error_handler` when one is configured (it can rewrite an
  error, or drop it by returning `nil`).
  """

  import Plug.Conn
  import Phoenix.Controller, only: [json: 2]

  require Logger

  alias AshRpc.ErrorFormatter
  alias AshRpc.ValueFormatter
  alias AshTypescript.FieldFormatter
  alias AshTypescript.Manifest.{Custom, Route, RouteArgument}
  alias AshTypescript.TypedController.{ArgumentDefault, Info}

  @reserved_keys ["_format", "action", "controller"]

  @doc false
  # A request key the handler never reads: one Phoenix sets, or an internal
  # `_`-prefixed one. `AshTypescript.Manifest.TypedRoutes` rejects arguments
  # named by one.
  @spec dropped_key?(String.t()) :: boolean()
  def dropped_key?(key), do: key in @reserved_keys or String.starts_with?(key, "_")

  @doc false
  # Handles a route request by resolving, formatting, casting and validating
  # arguments, then dispatching to the configured handler. `params` (Phoenix's
  # merged params) is not read: keys are resolved from the conn per source.
  def handle(conn, source_module, route_name, _params) do
    error_context = %{route: route_name, source_module: source_module}
    manifest = AshTypescript.manifest()
    route = fetch_route!(manifest, source_module, route_name)
    dsl_route = Enum.find(Info.typed_controller(source_module), &(&1.name == route_name))
    runtime = AshRpc.Runtime.from_manifest(manifest)

    {values, ambiguous} = resolve_inputs(conn, route)

    case cast_arguments(route, dsl_route, values, ambiguous, runtime) do
      {cast_params, []} ->
        conn
        |> put_private(:ash_typescript_route, dsl_route)
        |> put_private(:ash_typescript_manifest_route, route)
        |> dispatch(dsl_route.run, cast_params, error_context)

      {_cast_params, errors} ->
        send_errors(conn, 422, errors, error_context)
    end
  rescue
    e ->
      send_exception(conn, e, __STACKTRACE__, %{route: route_name, source_module: source_module})
  end

  # Answered with the exception's `Plug.Exception.status/1`, as Phoenix would.
  # Below 500 the exception is the answer (a `plug_status: 404` "not found"):
  # it is logged at debug and the client gets the status's reason phrase. A 500
  # is a bug: it is reraised once its response is sent, and whatever catches it
  # logs it. Either way the exception's message, which can carry internals (the
  # query of an `Ecto.NoResultsError`), is sent only under
  # `typed_controller_show_raised_errors`.
  defp send_exception(conn, exception, stacktrace, context) do
    status = Plug.Exception.status(exception)

    message =
      if AshTypescript.typed_controller_show_raised_errors?(), do: Exception.message(exception)

    if status < 500 do
      Logger.debug(fn ->
        "#{route_label(context)} raised\n" <> Exception.format(:error, exception, stacktrace)
      end)

      send_errors(conn, status, [status_error(status, message)], context)
    else
      send_internal_error(conn, status, message, context)
      reraise exception, stacktrace
    end
  end

  # Nothing has logged the exception this answers, so a failure here (a broken
  # `typed_controller_error_handler`) is logged and doesn't replace it.
  defp send_internal_error(conn, status, message, context) do
    send_errors(conn, status, [internal_error(message || "Internal server error")], context)
  rescue
    e ->
      Logger.error(
        "#{route_label(context)}: sending its error response failed\n" <>
          Exception.format(:error, e, __STACKTRACE__)
      )
  end

  defp route_label(context),
    do: "#{inspect(context.source_module)} route #{inspect(context.route)}"

  defp fetch_route!(manifest, source_module, route_name) do
    Custom.route(manifest, source_module, route_name) ||
      raise ArgumentError,
            "typed controller route #{inspect(route_name)} of #{inspect(source_module)} is not in " <>
              "the AshTypescript manifest. Add #{inspect(source_module)} to the manifest " <>
              "module's `typed_controllers:` option and recompile"
  end

  # Keys are resolved per source, never from the merged params. Path params
  # resolve by router segment name, and query and body keys by the argument's
  # client name. A key that matches nothing (another casing, an undeclared
  # name, a segment name used outside the path) is dropped. An argument hit
  # by more than one key or source is ambiguous: we can't tell which one the
  # caller meant.
  defp resolve_inputs(conn, %Route{} = route) do
    hits =
      [
        {conn.path_params, route.path_input_names},
        {empty_query_arrays(query_params(conn), route), route.client_input_names},
        {body_params(conn), route.client_input_names}
      ]
      |> Enum.flat_map(fn {params, names} ->
        Enum.flat_map(params, fn {key, value} ->
          key = to_string(key)

          with false <- dropped_key?(key),
               {:ok, name} <- Map.fetch(names, key) do
            [{name, value}]
          else
            _ -> []
          end
        end)
      end)
      |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))

    values = for {name, [value]} <- hits, into: %{}, do: {name, value}
    ambiguous = for {name, [_, _ | _]} <- hits, into: MapSet.new(), do: name
    {values, ambiguous}
  end

  # A query string can't carry an empty list as `name[]=` pairs, so route
  # helpers send `[]` as a bare `name=`: for an array argument, that is `[]`.
  defp empty_query_arrays(params, %Route{} = route) do
    arrays =
      for %RouteArgument{type: %{kind: :array}} = input <- route.inputs,
          into: MapSet.new(),
          do: input.client_name

    Map.new(params, fn {key, value} ->
      if value == "" and MapSet.member?(arrays, to_string(key)),
        do: {key, []},
        else: {key, value}
    end)
  end

  defp query_params(%Plug.Conn{query_params: %Plug.Conn.Unfetched{}} = conn),
    do: conn |> Plug.Conn.fetch_query_params() |> Map.fetch!(:query_params)

  defp query_params(%Plug.Conn{query_params: params}), do: params

  defp body_params(%Plug.Conn{body_params: %Plug.Conn.Unfetched{}}), do: %{}
  defp body_params(%Plug.Conn{body_params: params}), do: params

  # Every argument is checked, and errors are collected across all of them.
  defp cast_arguments(%Route{} = route, dsl_route, values, ambiguous, runtime) do
    dsl_args = Map.new(dsl_route.arguments, &{&1.name, &1})

    {params, errors} =
      Enum.reduce(route.inputs, {%{}, []}, fn %RouteArgument{} = input, {params, errors} ->
        if MapSet.member?(ambiguous, input.name) do
          {params, [ambiguous_param_error(input.client_name) | errors]}
        else
          dsl_arg = Map.fetch!(dsl_args, input.name)

          case cast_argument(input, dsl_arg, Map.fetch(values, input.name), runtime, route) do
            {:ok, value} -> {Map.put(params, input.name, value), errors}
            {:error, arg_errors} -> {params, Enum.reverse(arg_errors, errors)}
          end
        end
      end)

    {params, Enum.reverse(errors)}
  end

  # Like a create/update action argument (`Ash.Changeset`): an omitted
  # argument gets its `default` whatever `allow_nil?`, and is `required` only
  # when `RouteArgument.required?/1` (the predicate codegen types optionality
  # by). A sent value maps its client names to internal ones (strict on
  # decorated types), is cast and constrained, and stays `nil` when it is or
  # becomes `nil` (`null`, `""` under allow_empty?: false): no default, and a
  # `required` error when the argument isn't nilable.
  defp cast_argument(input, dsl_arg, :error, _runtime, route) do
    if RouteArgument.required?(input),
      do: {:error, [required_error(input.client_name)]},
      else: {:ok, default_value(dsl_arg, route)}
  end

  defp cast_argument(input, dsl_arg, {:ok, nil}, _runtime, _route),
    do: nil_or_required(input, dsl_arg)

  defp cast_argument(input, dsl_arg, {:ok, raw_value}, runtime, _route) do
    type = Ash.Type.get_type(dsl_arg.type)
    constraints = dsl_arg.constraints || []

    with {:ok, value} <- format_argument(raw_value, input, runtime),
         {:ok, cast} <- tag_cast_error(Ash.Type.cast_input(type, value, constraints), input),
         {:ok, constrained} <-
           tag_cast_error(Ash.Type.apply_constraints(type, cast, constraints), input) do
      if is_nil(constrained),
        do: nil_or_required(input, dsl_arg),
        else: {:ok, constrained}
    end
  end

  # A literal default was cast when the controller compiled
  # (`FoldArgumentConstraints`). A function or `{m, f, a}` default is called now
  # and its result cast like a sent value; a result that fails is the
  # application's bug, not the client's, so it raises (a 500, logged).
  defp default_value(dsl_arg, route) do
    if ArgumentDefault.computed?(dsl_arg.default) do
      value = ArgumentDefault.resolve(dsl_arg.default)

      case ArgumentDefault.cast(dsl_arg.type, dsl_arg.constraints || [], value) do
        {:ok, cast} ->
          cast

        {:error, message} ->
          raise ArgumentError,
                "The default of argument #{inspect(dsl_arg.name)} of route #{inspect(route.name)} " <>
                  "(#{inspect(route.source_module)}) returned #{inspect(value)}, which is not a " <>
                  "valid #{inspect(dsl_arg.type)}: #{message}"
      end
    else
      dsl_arg.default
    end
  end

  defp nil_or_required(input, dsl_arg) do
    if dsl_arg.allow_nil?,
      do: {:ok, nil},
      else: {:error, [required_error(input.client_name)]}
  end

  # Nested misses become `unknown_input` errors located under the argument.
  # `format_input/3` fails otherwise only on an invalid union shape, and route
  # arguments are plain data with no union at any depth
  # (`AshTypescript.Manifest.PlainData`), so misses are the only reasons.
  defp format_argument(raw_value, input, runtime) do
    case ValueFormatter.format_input(raw_value, input.type, runtime) do
      {:ok, value} ->
        {:ok, value}

      {:error, reasons} ->
        {:error,
         Enum.map(reasons, fn {:unknown_input, key, path} ->
           unknown_input_error(key, [input.client_name | path])
         end)}
    end
  end

  # `Ash.Type.cast_input/3` may return a bare `:error`; a `nil` error falls
  # through `normalize_cast_errors/1` to "is invalid".
  defp tag_cast_error({:ok, value}, _input), do: {:ok, value}

  defp tag_cast_error({:error, error}, input),
    do: {:error, invalid_argument_errors(input.client_name, error)}

  defp tag_cast_error(:error, input),
    do: {:error, invalid_argument_errors(input.client_name, nil)}

  defp send_errors(conn, status, errors, context) do
    formatter = AshTypescript.output_field_formatter()

    body = %{
      FieldFormatter.format_field_name(:errors, formatter) =>
        errors
        |> maybe_apply_error_handler(context)
        |> Enum.map(&ErrorFormatter.format(&1, formatter))
    }

    conn
    |> put_status(status)
    |> json(body)
  end

  defp unknown_input_error(key, path) do
    %{
      type: "unknown_input",
      message: "Unknown input %{field}",
      short_message: "Unknown input",
      vars: %{field: key},
      fields: [key],
      path: path
    }
  end

  defp required_error(key) do
    %{
      type: "required",
      message: "is required",
      short_message: "Required field",
      vars: %{field: key},
      fields: [key],
      path: []
    }
  end

  # One argument hit from more than one key or source (e.g. the trusted path
  # param `provider` plus an appended `?provider=`). We cannot tell which the
  # caller meant, so we reject rather than silently pick one.
  defp ambiguous_param_error(key) do
    %{
      type: "ambiguous_param",
      message: "resolves to a duplicate parameter name",
      short_message: "Ambiguous parameter",
      vars: %{field: key},
      fields: [key],
      path: []
    }
  end

  # A `nil` message is replaced by the status's reason phrase.
  defp status_error(status, message) do
    {type, short_message} = status_reason(status)

    %{
      type: type,
      message: message || short_message,
      short_message: short_message,
      vars: %{},
      fields: [],
      path: []
    }
  end

  # An exception's `plug_status` may be one Plug has no reason phrase for (499).
  defp status_reason(status) do
    {status |> Plug.Conn.Status.reason_atom() |> Atom.to_string(),
     Plug.Conn.Status.reason_phrase(status)}
  rescue
    ArgumentError -> {"error", "Error"}
  end

  defp internal_error(message) do
    %{
      type: "internal_error",
      message: message,
      short_message: "Internal error",
      vars: %{},
      fields: [],
      path: []
    }
  end

  # One error per constraint violation, mirroring how RPC surfaces each
  # Ash error separately rather than joining messages into one string.
  defp invalid_argument_errors(key, error) do
    case normalize_cast_errors(error) do
      [] ->
        [invalid_argument_error(key, "is invalid", %{})]

      normalized ->
        Enum.map(normalized, fn {msg, vars} -> invalid_argument_error(key, msg, vars) end)
    end
  end

  defp invalid_argument_error(key, message, vars) do
    %{
      type: "invalid_argument",
      message: message,
      short_message: "Invalid argument",
      vars: Map.put(vars, :field, key),
      fields: [key],
      path: []
    }
  end

  # Normalizes what `Ash.Type.cast_input/3` and `Ash.Type.apply_constraints/3`
  # return into `{message_template, vars}` pairs. Placeholders are left in the
  # template and the values kept in `vars`, matching RPC — the client
  # interpolates. `apply_constraints` returns a list of keyword lists, so a
  # single argument can produce several violations.
  defp normalize_cast_errors(error) when is_binary(error), do: [{error, %{}}]

  defp normalize_cast_errors(error) when is_list(error) do
    if Keyword.keyword?(error) and Keyword.has_key?(error, :message) do
      vars =
        error
        |> Keyword.drop([:message, :vars])
        |> Map.new()
        |> Map.merge(Map.new(Keyword.get(error, :vars) || []))

      [{Keyword.fetch!(error, :message), vars}]
    else
      Enum.flat_map(error, &normalize_cast_errors/1)
    end
  end

  # An exception's message and vars can carry internals, like a raised one's.
  defp normalize_cast_errors(error) when is_exception(error) do
    if AshTypescript.typed_controller_show_raised_errors?(),
      do: [{Exception.message(error), Map.new(Map.get(error, :vars) || [])}],
      else: [{"is invalid", %{}}]
  end

  defp normalize_cast_errors(_error), do: [{"is invalid", %{}}]

  defp dispatch(conn, handler, input, context) when is_function(handler, 2),
    do: handler.(conn, input) |> check_return!(context)

  defp dispatch(conn, handler, input, context) when is_atom(handler),
    do: handler.run(conn, input) |> check_return!(context)

  # A handler's bug, so it is raised: `handle/4` answers it as a 500, without the
  # returned term, which is internal application data (an {:error, struct}).
  defp check_return!(%Plug.Conn{} = conn, _context), do: conn

  defp check_return!(other, context) do
    raise "#{route_label(context)}: Route handler must return %Plug.Conn{}, " <>
            "got: #{inspect(other, limit: 50)}"
  end

  defp maybe_apply_error_handler(errors, context) do
    case AshTypescript.typed_controller_error_handler() do
      nil ->
        errors

      {module, function, extra_args} ->
        errors
        |> Enum.map(fn error -> apply(module, function, [error, context | extra_args]) end)
        |> Enum.reject(&is_nil/1)

      module when is_atom(module) ->
        errors
        |> Enum.map(fn error -> module.handle_error(error, context) end)
        |> Enum.reject(&is_nil/1)
    end
  end
end
