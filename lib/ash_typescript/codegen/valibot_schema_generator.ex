# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Codegen.ValibotSchemaGenerator do
  @moduledoc false
  # Generates Valibot validation schemas for Ash resources and actions.
  #
  # This module is a thin formatter adapter over `AshTypescript.Codegen.SchemaCore`.
  # It implements `AshTypescript.Codegen.SchemaFormatter` with Valibot-specific output
  # syntax (`v.pipe()` composition, `v.picklist`, `v.optional(schema)`, etc.).

  @behaviour AshTypescript.Codegen.SchemaFormatter

  alias AshTypescript.Codegen.{SchemaCore, StringPatterns}

  # ─────────────────────────────────────────────────────────────────
  # Type Constants
  # ─────────────────────────────────────────────────────────────────

  # Date/time and duration types share one pattern per family with the
  # zod generator (`StringPatterns`).
  @pattern_primitives Map.new(StringPatterns.types(), fn type ->
                        {type, "v.pipe(v.string(), v.regex(#{StringPatterns.pattern!(type)}))"}
                      end)

  @simple_primitives Map.merge(
                       %{
                         Ash.Type.Boolean => "v.boolean()",
                         Ash.Type.UUID => "v.pipe(v.string(), v.uuid())",
                         Ash.Type.UUIDv7 => "v.pipe(v.string(), v.uuid())",
                         Ash.Type.Date => "v.pipe(v.string(), v.isoDate())",
                         Ash.Type.DurationName => "v.string()",
                         Ash.Type.Decimal => "v.string()",
                         Ash.Type.Binary => "v.string()",
                         Ash.Type.UrlEncodedBinary => "v.string()",
                         Ash.Type.File => "v.any()",
                         # A function can never cross a JSON boundary, so there is nothing to
                         # validate; this matches the generated TS type (`export type Function = any`).
                         Ash.Type.Function => "v.any()",
                         Ash.Type.Term => "v.any()",
                         Ash.Type.Vector => "v.array(v.number())",
                         Ash.Type.Module => "v.string()"
                       },
                       @pattern_primitives
                     )

  # ─────────────────────────────────────────────────────────────────
  # SchemaFormatter callbacks
  # ─────────────────────────────────────────────────────────────────

  @impl true
  def any_schema, do: "v.any()"
  @impl true
  def library, do: :valibot
  @impl true
  def custom_imports, do: AshTypescript.Rpc.valibot_import_into_generated()
  @impl true
  def simple_primitives, do: @simple_primitives
  @impl true
  def format_array(inner, constraints) do
    pipes =
      []
      |> add_pipe_if(
        "v.minLength(#{Keyword.get(constraints, :min_length)})",
        not is_nil(Keyword.get(constraints, :min_length))
      )
      |> add_pipe_if(
        "v.maxLength(#{Keyword.get(constraints, :max_length)})",
        not is_nil(Keyword.get(constraints, :max_length))
      )

    build_pipe("v.array(#{inner})", pipes)
  end

  @impl true
  def wrap_optional(schema), do: "v.optional(#{schema})"
  @impl true
  def wrap_nullable(schema), do: "v.nullable(#{schema})"
  @impl true
  def wrap_lazy(schema), do: "v.lazy(() => #{schema})"
  @impl true
  def schema_type(type_name), do: "v.GenericSchema<#{type_name}>"
  @impl true
  def wrap_object(fields), do: "v.object({ #{fields} })"
  @impl true
  def wrap_union(schemas), do: "v.union([#{schemas}])"
  @impl true
  def wrap_record, do: "v.record(v.string(), v.any())"
  @impl true
  def format_enum(values), do: "v.picklist([#{values}])"
  @impl true
  def schema_suffix, do: AshTypescript.Rpc.valibot_schema_suffix()
  @impl true
  def generate_schemas_enabled?, do: AshTypescript.Rpc.generate_valibot_schemas?()
  @impl true
  def section_header, do: "Valibot Schemas for Input Resources"
  @impl true
  def library_prefix, do: "v"
  @impl true
  def import_statement(path), do: "import * as v from \"#{path}\";"
  @impl true
  def library_name, do: "Valibot"
  @impl true
  def configured_import_path, do: AshTypescript.Rpc.valibot_import_path()

  @impl true
  def format_string(constraints, require_non_empty) do
    if constraints == [] do
      if require_non_empty,
        do: "v.pipe(v.string(), v.minLength(1))",
        else: "v.string()"
    else
      build_string_valibot(constraints, require_non_empty)
    end
  end

  @impl true
  def format_integer(constraints) do
    pipes = number_constraint_pipes(constraints) ++ ["v.integer()"]
    build_pipe("v.number()", pipes)
  end

  @impl true
  def format_float(constraints) do
    pipes = number_constraint_pipes(constraints)
    build_pipe("v.number()", pipes)
  end

  # ─────────────────────────────────────────────────────────────────
  # Public API (delegates to SchemaCore)
  # ─────────────────────────────────────────────────────────────────

  @doc false
  def generate_valibot_schema(resource, action, rpc_action_name),
    do: SchemaCore.generate_action_schema(__MODULE__, resource, action, rpc_action_name)

  # ─────────────────────────────────────────────────────────────────
  # Private — string constraint builder (v.pipe style)
  # ─────────────────────────────────────────────────────────────────

  defp build_string_valibot(constraints, require_non_empty) do
    max_length = Keyword.get(constraints, :max_length)
    effective_min = SchemaCore.effective_min_length(constraints, require_non_empty)

    match = SchemaCore.js_match(Keyword.get(constraints, :match))

    pipes =
      []
      |> add_pipe_if("v.minLength(#{effective_min})", not is_nil(effective_min))
      |> add_pipe_if("v.maxLength(#{max_length})", not is_nil(max_length))
      |> add_regex_pipe(match)

    build_pipe("v.string()", pipes) <> skipped_regex_comment(match)
  end

  defp number_constraint_pipes(constraints) do
    []
    |> add_pipe_if(
      "v.minValue(#{fmt_num(Keyword.get(constraints, :min))})",
      not is_nil(Keyword.get(constraints, :min))
    )
    |> add_pipe_if(
      "v.maxValue(#{fmt_num(Keyword.get(constraints, :max))})",
      not is_nil(Keyword.get(constraints, :max))
    )
    |> add_pipe_if(
      "v.gtValue(#{fmt_num(Keyword.get(constraints, :greater_than))})",
      not is_nil(Keyword.get(constraints, :greater_than))
    )
    |> add_pipe_if(
      "v.ltValue(#{fmt_num(Keyword.get(constraints, :less_than))})",
      not is_nil(Keyword.get(constraints, :less_than))
    )
  end

  defp fmt_num(value), do: SchemaCore.js_number(value)

  defp add_pipe_if(pipes, _entry, false), do: pipes
  defp add_pipe_if(pipes, entry, true), do: [entry | pipes]

  defp build_pipe(base, []), do: base

  defp build_pipe(base, pipes) do
    pipe_actions = pipes |> Enum.reverse() |> Enum.join(", ")
    "v.pipe(#{base}, #{pipe_actions})"
  end

  defp add_regex_pipe(pipes, {:ok, literal}), do: ["v.regex(#{literal})" | pipes]
  defp add_regex_pipe(pipes, _no_regex), do: pipes

  defp skipped_regex_comment({:skip, reason}), do: " " <> SchemaCore.skipped_regex_comment(reason)
  defp skipped_regex_comment(_match), do: ""
end
