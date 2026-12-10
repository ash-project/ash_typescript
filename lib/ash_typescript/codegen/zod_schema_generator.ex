# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Codegen.ZodSchemaGenerator do
  @moduledoc false
  # Generates Zod validation schemas for Ash resources and actions.
  #
  # This module is a thin formatter adapter over `AshTypescript.Codegen.SchemaCore`.
  # It implements `AshTypescript.Codegen.SchemaFormatter` with Zod-specific output
  # syntax (method chaining, `z.enum`, `.optional()`, etc.).

  @behaviour AshTypescript.Codegen.SchemaFormatter

  alias AshTypescript.Codegen.{SchemaCore, StringPatterns}

  # ─────────────────────────────────────────────────────────────────
  # Type Constants
  # ─────────────────────────────────────────────────────────────────

  # Date/time and duration types share one pattern per family with the
  # valibot generator (`StringPatterns`).
  @pattern_primitives Map.new(StringPatterns.types(), fn type ->
                        {type, "z.string().regex(#{StringPatterns.pattern!(type)})"}
                      end)

  @simple_primitives Map.merge(
                       %{
                         Ash.Type.Boolean => "z.boolean()",
                         Ash.Type.UUID => "z.guid()",
                         Ash.Type.UUIDv7 => "z.guid()",
                         Ash.Type.Date => "z.iso.date()",
                         Ash.Type.DurationName => "z.string()",
                         Ash.Type.Decimal => "z.string()",
                         Ash.Type.Binary => "z.string()",
                         Ash.Type.UrlEncodedBinary => "z.string()",
                         Ash.Type.File => "z.any()",
                         # A function can never cross a JSON boundary, so there is nothing to
                         # validate; this matches the generated TS type (`export type Function = any`).
                         Ash.Type.Function => "z.any()",
                         Ash.Type.Term => "z.any()",
                         Ash.Type.Vector => "z.array(z.number())",
                         Ash.Type.Module => "z.string()"
                       },
                       @pattern_primitives
                     )

  # ─────────────────────────────────────────────────────────────────
  # SchemaFormatter callbacks
  # ─────────────────────────────────────────────────────────────────

  @impl true
  def any_schema, do: "z.any()"
  @impl true
  def library, do: :zod
  @impl true
  def custom_imports, do: AshTypescript.Rpc.zod_import_into_generated()
  @impl true
  def simple_primitives, do: @simple_primitives
  @impl true
  def format_array(inner, constraints) do
    "z.array(#{inner})"
    |> add_min(Keyword.get(constraints, :min_length))
    |> add_max(Keyword.get(constraints, :max_length))
  end

  @impl true
  def wrap_optional(schema), do: "#{schema}.optional()"
  @impl true
  def wrap_nullable(schema), do: "#{schema}.nullable()"
  @impl true
  def wrap_lazy(schema), do: "z.lazy(() => #{schema})"
  @impl true
  def schema_type(type_name), do: "z.ZodType<#{type_name}>"
  @impl true
  def wrap_object(fields), do: "z.object({ #{fields} })"
  @impl true
  def wrap_union(schemas), do: "z.union([#{schemas}])"
  @impl true
  def wrap_record, do: "z.record(z.string(), z.any())"
  @impl true
  def format_enum(values), do: "z.enum([#{values}])"
  @impl true
  def schema_suffix, do: AshTypescript.Rpc.zod_schema_suffix()
  @impl true
  def generate_schemas_enabled?, do: AshTypescript.Rpc.generate_zod_schemas?()
  @impl true
  def section_header, do: "Zod Schemas for Input Resources"
  @impl true
  def library_prefix, do: "z"
  @impl true
  def import_statement(path), do: "import { z } from \"#{path}\";"
  @impl true
  def library_name, do: "Zod"
  @impl true
  def configured_import_path, do: AshTypescript.Rpc.zod_import_path()

  @impl true
  def format_string(constraints, require_non_empty) do
    if constraints == [] do
      if require_non_empty, do: "z.string().min(1)", else: "z.string()"
    else
      build_string_zod(constraints, require_non_empty)
    end
  end

  @impl true
  def format_integer(constraints) do
    if constraints == [] do
      "z.number().int()"
    else
      "z.number().int()"
      |> add_min(Keyword.get(constraints, :min))
      |> add_max(Keyword.get(constraints, :max))
    end
  end

  @impl true
  def format_float(constraints) do
    if constraints == [] do
      "z.number()"
    else
      "z.number()"
      |> add_min(Keyword.get(constraints, :min))
      |> add_max(Keyword.get(constraints, :max))
      |> add_gt(Keyword.get(constraints, :greater_than))
      |> add_lt(Keyword.get(constraints, :less_than))
    end
  end

  # ─────────────────────────────────────────────────────────────────
  # Public API (delegates to SchemaCore)
  # ─────────────────────────────────────────────────────────────────

  @doc false
  def generate_zod_schema(resource, action, rpc_action_name),
    do: SchemaCore.generate_action_schema(__MODULE__, resource, action, rpc_action_name)

  # ─────────────────────────────────────────────────────────────────
  # Private — string constraint builder (method-chain style)
  # ─────────────────────────────────────────────────────────────────

  defp build_string_zod(constraints, require_non_empty) do
    max_length = Keyword.get(constraints, :max_length)
    effective_min = SchemaCore.effective_min_length(constraints, require_non_empty)

    "z.string()"
    |> add_string_min(effective_min)
    |> add_string_max(max_length)
    |> add_string_regex(SchemaCore.js_match(Keyword.get(constraints, :match)))
  end

  defp add_min(s, nil), do: s
  defp add_min(s, n), do: "#{s}.min(#{SchemaCore.js_number(n)})"

  defp add_max(s, nil), do: s
  defp add_max(s, n), do: "#{s}.max(#{SchemaCore.js_number(n)})"

  defp add_gt(s, nil), do: s
  defp add_gt(s, n), do: "#{s}.gt(#{SchemaCore.js_number(n)})"

  defp add_lt(s, nil), do: s
  defp add_lt(s, n), do: "#{s}.lt(#{SchemaCore.js_number(n)})"

  defp add_string_min(s, nil), do: s
  defp add_string_min(s, n), do: "#{s}.min(#{n})"

  defp add_string_max(s, nil), do: s
  defp add_string_max(s, n), do: "#{s}.max(#{n})"

  defp add_string_regex(s, nil), do: s
  defp add_string_regex(s, {:ok, literal}), do: "#{s}.regex(#{literal})"

  defp add_string_regex(s, {:skip, reason}),
    do: "#{s} #{SchemaCore.skipped_regex_comment(reason)}"
end
