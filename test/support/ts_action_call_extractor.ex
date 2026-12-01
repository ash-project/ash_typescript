# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Test.TsActionCallExtractor do
  @moduledoc """
  Extracts RPC action calls from TypeScript test files.

  Parses function calls in the format `await functionName({...});` and converts
  them to Elixir test data that can be used to generate runtime validation tests.
  Comments are ignored. A value that is a name bound in the file to a literal
  (`const money: Money = {...};`) is replaced by the literal, and a
  `headers: buildCSRFHeaders()` property is dropped; a call that passes any
  other variable or call can't be parsed and is left out.

  ## Expected Format

  The TypeScript files must follow this strict format:

      await createTodo({
        input: {title: "Test"},
        fields: ["id"]
      });

  ## Example

      iex> extract_calls(~S'''
      ...> await createTodo({
      ...>   input: {title: "Test"},
      ...>   fields: ["id"]
      ...> });
      ...> ''')
      [%{
        function_name: "createTodo",
        action_name: "create_todo",
        config: %{"input" => %{"title" => "Test"}, "fields" => ["id"]}
      }]
  """

  @doc """
  Extract all RPC calls from a TypeScript file or content string.

  Returns a list of maps containing:
  - `:function_name` - The camelCase function name from TypeScript
  - `:action_name` - The snake_case action name for Elixir
  - `:config` - The parsed configuration map
  """
  def extract_calls(content) when is_binary(content) do
    content = remove_comments(content)
    bindings = literal_bindings(content)

    # Pattern: await functionName({...});
    # We need to find the function name and then extract content until ");",
    # accounting for nested parentheses
    pattern = ~r/await\s+(\w+)\(/

    pattern
    |> Regex.scan(content, capture: :all, return: :index)
    |> Enum.map(fn [{match_start, match_len}, {func_start, func_len}] ->
      function_name = binary_part(content, func_start, func_len)

      # Position right after the opening parenthesis. Regex.scan/3 gives byte
      # offsets; extract_until_closing/2 walks graphemes (String.at/2).
      start_pos = String.length(binary_part(content, 0, match_start + match_len))

      # Extract until we find ");" accounting for nesting
      case extract_until_closing(content, start_pos) do
        {:ok, arg_string} ->
          action_name = AshRpc.Case.camel_to_snake_case(function_name)

          arg_string =
            arg_string
            |> outside_strings(&substitute_bindings(&1, bindings))
            |> outside_strings(&drop_call_properties/1)

          case ts_to_map(arg_string) do
            {:ok, config} ->
              %{
                function_name: function_name,
                action_name: action_name,
                config: config
              }

            {:error, _reason} ->
              nil
          end

        {:error, _reason} ->
          nil
      end
    end)
    |> Enum.reject(&is_nil/1)
  end

  @doc """
  The number of `await fn(` calls in `content` outside comments: the calls
  `extract_calls/1` tries to extract.
  """
  def awaited_count(content) when is_binary(content),
    do: length(Regex.scan(~r/await\s+\w+\(/, remove_comments(content)))

  # The file's `const name = <literal>;` and `const name: Type = <literal>;`
  # bindings, by name: an object, array, string, number, boolean or null,
  # optionally `as const`. Scopes are ignored, so a name bound to two
  # different literals is left out, and so is a const bound to anything else
  # (a call, an expression): a call that uses it fails to parse and is dropped.
  @binding ~r/\bconst\s+([A-Za-z_$][\w$]*)(?:\s*:\s*[^=;]+?)?\s*=\s*/
  @scalar ~r/\A(?:"(?:[^"\\]|\\.)*"|-?\d+(?:\.\d+)?|true|false|null)/
  @binding_end ~r/\A\s*(?:as\s+const\s*)?;/

  defp literal_bindings(content) do
    {bindings, conflicting} =
      @binding
      |> Regex.scan(content, return: :index)
      |> Enum.reduce({%{}, []}, fn [{start, len}, {name_start, name_len}],
                                   {bindings, conflicting} ->
        name = binary_part(content, name_start, name_len)
        rest = binary_part(content, start + len, byte_size(content) - start - len)

        case literal_value(rest) do
          {:ok, value} ->
            value = outside_strings(value, &substitute_bindings(&1, bindings))

            case Map.fetch(bindings, name) do
              {:ok, ^value} -> {bindings, conflicting}
              {:ok, _other} -> {bindings, [name | conflicting]}
              :error -> {Map.put(bindings, name, value), conflicting}
            end

          :error ->
            {bindings, conflicting}
        end
      end)

    Map.drop(bindings, conflicting)
  end

  defp literal_value(<<open, _::binary>> = rest) when open in [?{, ?[] do
    with {:ok, value, after_value} <- balanced(rest, 0, false, <<>>),
         true <- Regex.match?(@binding_end, after_value) do
      {:ok, value}
    else
      _ -> :error
    end
  end

  defp literal_value(rest) do
    with [value] <- Regex.run(@scalar, rest),
         after_value = binary_part(rest, byte_size(value), byte_size(rest) - byte_size(value)),
         true <- Regex.match?(@binding_end, after_value) do
      {:ok, value}
    else
      _ -> :error
    end
  end

  # The text of a `{…}` or `[…]` literal up to its matching close, and what follows it.
  defp balanced(<<>>, _depth, _in_string, _acc), do: :error

  defp balanced(<<?\\, c, rest::binary>>, depth, true, acc),
    do: balanced(rest, depth, true, <<acc::binary, ?\\, c>>)

  defp balanced(<<?", rest::binary>>, depth, in_string, acc),
    do: balanced(rest, depth, not in_string, <<acc::binary, ?">>)

  defp balanced(<<c, rest::binary>>, depth, false, acc) when c in [?{, ?[],
    do: balanced(rest, depth + 1, false, <<acc::binary, c>>)

  defp balanced(<<c, rest::binary>>, 1, false, acc) when c in [?}, ?]],
    do: {:ok, <<acc::binary, c>>, rest}

  defp balanced(<<c, rest::binary>>, depth, false, acc) when c in [?}, ?]],
    do: balanced(rest, depth - 1, false, <<acc::binary, c>>)

  defp balanced(<<c, rest::binary>>, depth, in_string, acc),
    do: balanced(rest, depth, in_string, <<acc::binary, c>>)

  # Applies `fun` to the text between string literals, leaving the strings as
  # written.
  defp outside_strings(text, fun) do
    ~r/"(?:[^"\\]|\\.)*"/
    |> Regex.split(text, include_captures: true)
    |> Enum.map_join(fn
      "\"" <> _ = string -> string
      code -> fun.(code)
    end)
  end

  # A bare identifier in a value position (after `:`, `[` or `,`, before `,`,
  # `}` or `]`) that names a literal binding becomes the binding's text.
  defp substitute_bindings(code, bindings) when map_size(bindings) == 0, do: code

  defp substitute_bindings(code, bindings) do
    Regex.replace(~r/([:\[,]\s*)([A-Za-z_$][\w$]*)(?=\s*[,}\]])/, code, fn whole, pre, name ->
      case Map.fetch(bindings, name) do
        {:ok, value} -> pre <> value
        :error -> whole
      end
    end)
  end

  # `headers: buildCSRFHeaders()` is not sent on the wire, so it is dropped. Any
  # other property whose value is a call stays, so the call fails to parse.
  defp drop_call_properties(code) do
    code
    |> String.replace(~r/,\s*headers\s*:\s*[\w$.]+\(\s*\)(?=\s*[,}])/, "")
    |> String.replace(~r/headers\s*:\s*[\w$.]+\(\s*\)\s*,/, "")
  end

  # Extract content from start_pos until we find ");" at the correct nesting level
  defp extract_until_closing(content, start_pos) do
    extract_until_closing_recursive(content, start_pos, 0, false, false, "")
  end

  defp extract_until_closing_recursive(content, pos, depth, in_string, escaped, acc) do
    case String.at(content, pos) do
      nil ->
        {:error, :no_closing}

      "\\" when in_string ->
        extract_until_closing_recursive(
          content,
          pos + 1,
          depth,
          in_string,
          not escaped,
          acc <> "\\"
        )

      "\"" when not escaped ->
        extract_until_closing_recursive(
          content,
          pos + 1,
          depth,
          not in_string,
          false,
          acc <> "\""
        )

      "(" when not in_string ->
        extract_until_closing_recursive(content, pos + 1, depth + 1, in_string, false, acc <> "(")

      ")" when not in_string ->
        if depth == 0 do
          # Check if we're followed by optional whitespace and then ";"
          # Look ahead to find ";" after any whitespace
          check_pos = pos + 1
          check_result = check_for_semicolon(content, check_pos)

          if check_result do
            {:ok, acc}
          else
            # Not the final closing, continue
            extract_until_closing_recursive(content, pos + 1, depth, in_string, false, acc <> ")")
          end
        else
          extract_until_closing_recursive(
            content,
            pos + 1,
            depth - 1,
            in_string,
            false,
            acc <> ")"
          )
        end

      char ->
        extract_until_closing_recursive(content, pos + 1, depth, in_string, false, acc <> char)
    end
  end

  # Check if a semicolon appears at or after the given position, skipping whitespace
  defp check_for_semicolon(content, pos) do
    case String.at(content, pos) do
      nil -> false
      ";" -> true
      char when char in [" ", "\t", "\n", "\r"] -> check_for_semicolon(content, pos + 1)
      _ -> false
    end
  end

  # Convert TypeScript object literal to Elixir map.
  #
  # Performs the following transformations:
  # 1. Remove comments (// and /* */)
  # 2. Remove trailing commas
  # 3. Quote unquoted object keys
  # 4. Replace undefined with null
  # 5. Remove TypeScript-specific syntax (as const)
  # 6. Parse as JSON
  defp ts_to_map(ts_string) do
    json_string =
      ts_string
      |> remove_comments()
      |> remove_trailing_commas()
      |> quote_object_keys()
      |> String.replace("undefined", "null")
      |> remove_as_const()

    with {:error, reason} <- Jason.decode(json_string) do
      {:error, {:json_parse_error, reason}}
    end
  rescue
    e -> {:error, {:exception, e}}
  end

  # Remove JavaScript/TypeScript comments.
  #
  # Handles both single-line (//) and multi-line (/* */) comments.
  defp remove_comments(string) do
    string
    # Remove multi-line comments first (they can span multiple lines)
    |> String.replace(~r/\/\*.*?\*\//s, "")
    # Remove single-line comments (from // to end of line), but not a // inside
    # a string literal ("https://…")
    |> String.split("\n")
    |> Enum.map_join("\n", &remove_line_comment(&1, "", false))
  end

  defp remove_line_comment("", acc, _in_string), do: acc
  defp remove_line_comment("//" <> _rest, acc, false), do: acc

  defp remove_line_comment("\\" <> <<c::utf8, rest::binary>>, acc, true),
    do: remove_line_comment(rest, acc <> "\\" <> <<c::utf8>>, true)

  defp remove_line_comment("\"" <> rest, acc, in_string),
    do: remove_line_comment(rest, acc <> "\"", not in_string)

  defp remove_line_comment(<<c::utf8, rest::binary>>, acc, in_string),
    do: remove_line_comment(rest, acc <> <<c::utf8>>, in_string)

  # Remove trailing commas before closing braces or brackets.
  #
  # Examples:
  # - {a: 1,} -> {a: 1}
  # - [1, 2,] -> [1, 2]
  defp remove_trailing_commas(string) do
    string
    |> String.replace(~r/,(\s*[}\]])/, "\\1")
  end

  # Quote unquoted object keys while preserving strings.
  #
  # Uses a state machine to track whether we're inside a string literal,
  # and only quotes keys when outside of strings.
  #
  # Examples:
  # - {input: {...}} -> {"input": {...}}
  # - {title: "value: with colon"} -> {"title": "value: with colon"}
  defp quote_object_keys(string) do
    quote_object_keys_recursive(string, "", false, false)
  end

  defp quote_object_keys_recursive("", acc, _in_string, _escaped) do
    acc
  end

  defp quote_object_keys_recursive(<<"\\"::binary, rest::binary>>, acc, true, _escaped) do
    # Escape character inside string
    quote_object_keys_recursive(rest, acc <> "\\", true, true)
  end

  defp quote_object_keys_recursive(<<"\""::binary, rest::binary>>, acc, in_string, false) do
    # Quote - toggle string state if not escaped
    quote_object_keys_recursive(rest, acc <> "\"", not in_string, false)
  end

  defp quote_object_keys_recursive(string, acc, false, _escaped) do
    # Outside string - look for unquoted keys (word followed by colon)
    case Regex.run(~r/^(\s*)(\w+)(\s*):/, string) do
      [match, ws1, key, ws2] ->
        # Found an unquoted key
        rest = String.slice(string, String.length(match)..-1//1)
        quoted = "#{ws1}\"#{key}\"#{ws2}:"
        quote_object_keys_recursive(rest, acc <> quoted, false, false)

      nil ->
        # No unquoted key - take first character and continue
        <<char::binary-size(1), rest::binary>> = string
        quote_object_keys_recursive(rest, acc <> char, false, false)
    end
  end

  defp quote_object_keys_recursive(
         <<char::binary-size(1), rest::binary>>,
         acc,
         in_string,
         _escaped
       ) do
    # Inside string or after processing escape - just append character
    quote_object_keys_recursive(rest, acc <> char, in_string, false)
  end

  # Remove TypeScript type assertions (as Type).
  #
  # Examples:
  # - ["id", "title"] as const -> ["id", "title"]
  # - "user-uuid" as UUID -> "user-uuid"
  # - value as SomeType -> value
  defp remove_as_const(string) do
    string
    # Remove 'as Type' assertions where Type is an identifier (const, UUID, string, etc.)
    |> String.replace(~r/\s+as\s+[A-Za-z_][A-Za-z0-9_]*/, "")
  end
end
