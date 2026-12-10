# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.TypedController.ArgumentDefault do
  @moduledoc false
  # A route argument's `default`, as Ash treats an action argument's: a literal
  # is cast and constrained once, at compile time (`FoldArgumentConstraints`);
  # a zero-arity function or an `{m, f, a}` tuple is called per request and its
  # result cast and constrained then (`RequestHandler`).

  @doc "Whether the default is computed per request (a function or `{m, f, a}`)."
  def computed?(default) when is_function(default, 0), do: true

  def computed?({m, f, a}) when is_atom(m) and is_atom(f) and is_list(a), do: true
  def computed?(_default), do: false

  @doc "Calls a computed default; a literal is returned as is."
  def resolve(default) when is_function(default, 0), do: default.()
  def resolve({m, f, a}) when is_atom(m) and is_atom(f) and is_list(a), do: apply(m, f, a)
  def resolve(default), do: default

  @doc """
  Casts and constrains a default value like a sent one. `nil` stays `nil`.
  Returns `{:ok, value}` or `{:error, message}`.
  """
  def cast(_type, _constraints, nil), do: {:ok, nil}

  def cast(type, constraints, value) do
    type = Ash.Type.get_type(type)

    with {:ok, cast} <- tag(Ash.Type.cast_input(type, value, constraints)) do
      tag(Ash.Type.apply_constraints(type, cast, constraints))
    end
  end

  defp tag({:ok, value}), do: {:ok, value}
  defp tag({:error, error}), do: {:error, describe(error)}
  defp tag(:error), do: {:error, describe(nil)}

  defp describe(nil), do: "is invalid"
  defp describe(message) when is_binary(message), do: message
  defp describe(%{__exception__: true} = error), do: Exception.message(error)

  defp describe(error) when is_list(error) do
    if Keyword.keyword?(error) do
      {message, vars} = Keyword.pop(error, :message, "is invalid")

      Enum.reduce(vars, to_string(message), fn {key, value}, message ->
        String.replace(message, "%{#{key}}", var_text(value))
      end)
    else
      Enum.map_join(error, "; ", &describe/1)
    end
  end

  defp describe(error), do: inspect(error)

  defp var_text(value) when is_binary(value) or is_number(value) or is_atom(value),
    do: to_string(value)

  defp var_text(value), do: inspect(value)
end
