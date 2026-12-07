# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.Errors do
  @moduledoc """
  Central error processing module for RPC operations.

  Handles error transformation, unwrapping, and formatting for TypeScript clients.
  Uses the AshTypescript.Rpc.Error protocol to extract minimal information from exceptions.
  """

  require Logger

  alias AshTypescript.Manifest.Custom
  alias AshTypescript.Rpc.DefaultErrorHandler
  alias AshTypescript.Rpc.Error, as: ErrorProtocol

  @doc """
  Transforms errors into standardized RPC error responses.

  Processes errors through the following pipeline:
  1. Convert to Ash error class using Ash.Error.to_error_class
  2. Unwrap nested error structures
  3. Transform via Error protocol
  4. Apply resource-level error handler (if configured)
  5. Apply domain-level error handler (if configured)
  6. Interpolate variables into messages
  """
  @spec to_errors(term(), atom() | nil, atom() | nil, atom() | nil, map()) :: list(map())
  def to_errors(errors, domain \\ nil, resource \\ nil, action \\ nil, context \\ %{})

  def to_errors(errors, domain, resource, action, context) do
    ash_error = Ash.Error.to_error_class(errors)

    ash_error
    |> unwrap_errors()
    |> Enum.map(&process_single_error(&1, domain, resource, action, context))
    |> List.flatten()
    |> Enum.reject(&is_nil/1)
    |> Enum.map(&format_error_field_names(&1, resource))
  end

  @doc """
  Builds a generic client-facing error for a term no handler recognises.

  The term is logged server-side under a fresh error id and the client only
  receives that id, so internal state never reaches the response.
  """
  @spec unhandled_error(term()) :: map()
  def unhandled_error(error), do: handle_unimplemented_error(error, false)

  @doc """
  Unwraps nested error structures from Ash error classes.
  """
  @spec unwrap_errors(term()) :: list(term())
  def unwrap_errors(%{errors: errors}) when is_list(errors) do
    Enum.flat_map(errors, &unwrap_errors/1)
  end

  def unwrap_errors(%{errors: error}) when not is_list(error) do
    unwrap_errors([error])
  end

  def unwrap_errors(errors) when is_list(errors) do
    Enum.flat_map(errors, &unwrap_errors/1)
  end

  def unwrap_errors(error) do
    [error]
  end

  defp process_single_error(error, domain, resource, _action, context) do
    # Check if we should show raised errors
    show_raised_errors? = get_show_raised_errors?(domain)

    transformed_error =
      if show_raised_errors? and is_exception(error) do
        # When show_raised_errors? is true, always expose the actual exception message
        %{
          message: Exception.message(error),
          short_message: error.__struct__ |> Module.split() |> List.last(),
          type: Macro.underscore(error.__struct__ |> Module.split() |> List.last()),
          vars: %{},
          fields: [],
          path: Map.get(error, :path, [])
        }
      else
        # Use protocol implementation or fallback
        if ErrorProtocol.impl_for(error) do
          try do
            ErrorProtocol.to_error(error)
          rescue
            e ->
              Logger.warning("""
              Failed to transform error via protocol: #{inspect(e)}
              Original error: #{inspect(error)}
              """)

              fallback_error_response(error, false)
          end
        else
          handle_unimplemented_error(error, false)
        end
      end

    # Apply resource-level error handler if configured
    transformed_error =
      if resource && function_exported?(resource, :handle_rpc_error, 2) do
        apply_error_handler(
          {resource, :handle_rpc_error, []},
          transformed_error,
          context
        )
      else
        transformed_error
      end

    # Apply domain-level error handler if configured
    transformed_error =
      if domain do
        handler = get_domain_error_handler(domain)
        apply_error_handler(handler, transformed_error, context)
      else
        transformed_error
      end

    # Apply default error handler for variable interpolation
    DefaultErrorHandler.handle_error(transformed_error, context)
  end

  defp apply_error_handler({module, function, args}, error, context) do
    case apply(module, function, [error, context | args]) do
      nil -> nil
      handled -> handled
    end
  rescue
    e ->
      handler_failure(inspect(e), __STACKTRACE__, {module, function, args}, error)
  catch
    kind, reason ->
      handler_failure(
        "#{kind}: #{inspect(reason)}",
        __STACKTRACE__,
        {module, function, args},
        error
      )
  end

  # Error handlers are the application's hook for redacting or suppressing errors
  # before they reach the client, so a handler that fails must fail closed - never
  # fall back to the unredacted error it was supposed to sanitize.
  defp handler_failure(reason, stacktrace, handler, error) do
    uuid = Ash.UUID.generate()

    Logger.error("""
    Error handler failed, returning a generic error instead of the unhandled one.
    Error ID: #{uuid}
    Handler: #{inspect(handler)}
    Failure: #{reason}
    Original error: #{inspect(error)}
    #{Exception.format_stacktrace(stacktrace)}
    """)

    generic_internal_error(uuid, [])
  end

  defp generic_internal_error(uuid, path) do
    %{
      message: "Something went wrong. Unique error id: #{uuid}",
      short_message: "Internal error",
      type: "internal_error",
      vars: %{},
      fields: [],
      path: path,
      error_id: uuid
    }
  end

  defp get_domain_error_handler(domain) do
    # Check if domain has RPC configuration with error handler
    with true <- function_exported?(domain, :spark_dsl_config, 0),
         {:ok, handler} <-
           Spark.Dsl.Extension.fetch_opt(domain, [:typescript_rpc], :error_handler) do
      case handler do
        {module, function, args} -> {module, function, args}
        module when is_atom(module) -> {module, :handle_error, []}
        _ -> {DefaultErrorHandler, :handle_error, []}
      end
    else
      _ ->
        {DefaultErrorHandler, :handle_error, []}
    end
  end

  defp get_show_raised_errors?(nil), do: false

  defp get_show_raised_errors?(domain) do
    AshTypescript.Rpc.Info.typescript_rpc_show_raised_errors?(domain)
  end

  defp handle_unimplemented_error(error, _show_raised_errors?) when is_exception(error) do
    uuid = Ash.UUID.generate()

    # Log the full error details for debugging (only visible server-side)
    Logger.warning("""
    Unhandled error in RPC (no protocol implementation).
    Error ID: #{uuid}
    Error type: #{inspect(error.__struct__)}
    Message: #{Exception.message(error)}

    To handle this error type, implement the AshTypescript.Rpc.Error protocol:

    defimpl AshTypescript.Rpc.Error, for: #{inspect(error.__struct__)} do
      def to_error(error) do
        %{
          message: error.message,
          short_message: "Error description",
          type: "error_type",
          vars: %{},
          fields: [],
          path: error.path || []
        }
      end
    end
    """)

    generic_internal_error(uuid, Map.get(error, :path, []))
  end

  defp handle_unimplemented_error(error, _show_raised_errors?) do
    uuid = Ash.UUID.generate()

    Logger.warning("""
    Unhandled non-exception error in RPC.
    Error ID: #{uuid}
    Error: #{inspect(error)}
    """)

    generic_internal_error(uuid, [])
  end

  defp fallback_error_response(error, _show_raised_errors?) when is_exception(error) do
    %{
      message: "something went wrong",
      short_message: "Error",
      type: "error",
      vars: %{},
      fields: [],
      path: Map.get(error, :path, [])
    }
  end

  defp fallback_error_response(_error, _show_raised_errors?) do
    %{
      message: "something went wrong",
      short_message: "Error",
      type: "error",
      vars: %{},
      fields: [],
      path: []
    }
  end

  # Formats field names in error structures for client consumption.
  # Applies resource-level field_names mappings (if resource is known) and output formatter.
  # Also serializes values to ensure they are JSON-safe via serialize_error/1.
  defp format_error_field_names(error, resource) when is_map(error) do
    formatter = AshTypescript.Rpc.output_field_formatter()

    error
    |> format_fields_array(resource, formatter)
    |> format_path_array(formatter)
    |> format_vars_field(resource, formatter)
    |> serialize_error()
  end

  defp format_error_field_names(error, _resource), do: error

  defp format_fields_array(%{fields: fields} = error, resource, formatter)
       when is_list(fields) do
    formatted_fields =
      Enum.map(fields, fn field ->
        AshTypescript.FieldFormatter.format_field_for_client(
          field,
          Custom.resolve_resource(resource),
          formatter
        )
      end)

    %{error | fields: formatted_fields}
  end

  defp format_fields_array(error, _resource, _formatter), do: error

  defp format_path_array(%{path: path} = error, formatter) when is_list(path) do
    # Path segments use simple formatting (no resource-level mappings)
    formatted_path =
      Enum.map(path, fn
        segment when is_atom(segment) ->
          AshTypescript.FieldFormatter.format_field_name(to_string(segment), formatter)

        segment when is_binary(segment) ->
          AshTypescript.FieldFormatter.format_field_name(segment, formatter)

        other ->
          other
      end)

    %{error | path: formatted_path}
  end

  defp format_path_array(error, _formatter), do: error

  defp format_vars_field(%{vars: vars} = error, resource, formatter) when is_map(vars) do
    formatted_vars =
      Enum.into(vars, %{}, fn
        {:field, field} ->
          {:field,
           AshTypescript.FieldFormatter.format_field_for_client(
             field,
             Custom.resolve_resource(resource),
             formatter
           )}

        other ->
          other
      end)

    %{error | vars: formatted_vars}
  end

  defp format_vars_field(error, _resource, _formatter), do: error

  defp serialize_error(nil), do: nil

  defp serialize_error(value) when is_binary(value), do: value

  defp serialize_error(value) when is_number(value), do: value

  defp serialize_error(value) when is_boolean(value), do: value

  defp serialize_error(value) when is_atom(value), do: Atom.to_string(value)

  defp serialize_error(value) when is_tuple(value) do
    value
    |> Tuple.to_list()
    |> Enum.map(&serialize_error/1)
  end

  defp serialize_error(value) when is_list(value) do
    cond do
      value == [] ->
        []

      Keyword.keyword?(value) ->
        Enum.into(value, %{}, fn {key, val} ->
          {to_string(key), serialize_error(val)}
        end)

      List.ascii_printable?(value) ->
        List.to_string(value)

      true ->
        Enum.map(value, &serialize_error/1)
    end
  end

  defp serialize_error(%DateTime{} = value), do: DateTime.to_iso8601(value)
  defp serialize_error(%Date{} = value), do: Date.to_iso8601(value)
  defp serialize_error(%Time{} = value), do: Time.to_iso8601(value)
  defp serialize_error(%NaiveDateTime{} = value), do: NaiveDateTime.to_iso8601(value)
  defp serialize_error(%Decimal{} = value), do: Decimal.to_string(value, :normal)
  defp serialize_error(%Ash.CiString{} = value), do: Ash.CiString.value(value)
  defp serialize_error(%Regex{} = value), do: inspect(value)

  # Structs we have no serialization for are reduced to their module name.
  # Unwrapping them with Map.from_struct/1 would emit every field to the client,
  # defeating redaction the struct itself declares - `Ash.ForbiddenField`, for
  # instance, hides the `original_value` the actor is not allowed to see.
  defp serialize_error(%module{}) do
    Logger.warning("""
    Dropped a #{inspect(module)} value while serializing an RPC error.

    Structs without a known serialization are replaced with their module name so
    their fields are not disclosed to the client. Convert the value to a string,
    number, or plain map before putting it in an error's `vars` or `path`.
    """)

    opaque_term(module)
  end

  defp serialize_error(value) when is_map(value) do
    Enum.into(value, %{}, fn {key, val} ->
      {key, serialize_error(val)}
    end)
  end

  defp serialize_error(value) when is_pid(value), do: opaque_term(PID)
  defp serialize_error(value) when is_reference(value), do: opaque_term(Reference)
  defp serialize_error(value) when is_function(value), do: opaque_term(Function)

  defp serialize_error(value), do: value

  defp opaque_term(module), do: "##{inspect(module)}<>"
end
