# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Codegen.SchemaCore do
  @moduledoc false
  # Shared logic for schema generation across all validation library targets.
  #
  # All resource introspection, topological sorting, field resolution, and structural
  # code generation lives here. Output syntax is delegated to a module implementing
  # `AshTypescript.Codegen.SchemaFormatter`.
  #
  # Consumers (e.g. `ZodSchemaGenerator`) pass `__MODULE__` as the first `formatter`
  # argument to each public function.

  alias Ash.Info.Manifest.Type, as: SpecType
  alias AshTypescript.Codegen.{ClientNames, CustomTypeAliases, TypeMapper}
  alias AshTypescript.Codegen.Helpers, as: CodegenHelpers
  alias AshTypescript.CustomTypes
  alias AshTypescript.CustomTypes.{MapType, Scalar}
  alias AshTypescript.Manifest.Custom
  alias AshTypescript.Rpc.Codegen.Helpers.ActionIntrospection
  alias AshTypescript.TypeSystem.Introspection

  # Ash.Info.Manifest.Type kinds → corresponding Ash type module, used to look up
  # static primitive schemas in `formatter.simple_primitives()`. Only listed
  # for kinds that have a 1:1 module correspondence and don't need
  # constraint-driven formatting (string/integer/float/atom/etc. are handled
  # directly by their kind in the dispatch).
  @kind_to_ash_module %{
    boolean: Ash.Type.Boolean,
    uuid: Ash.Type.UUID,
    date: Ash.Type.Date,
    time: Ash.Type.Time,
    time_usec: Ash.Type.TimeUsec,
    datetime: Ash.Type.DateTime,
    utc_datetime: Ash.Type.UtcDatetime,
    utc_datetime_usec: Ash.Type.UtcDatetimeUsec,
    naive_datetime: Ash.Type.NaiveDatetime,
    duration: Ash.Type.Duration,
    decimal: Ash.Type.Decimal,
    binary: Ash.Type.Binary,
    term: Ash.Type.Term
  }

  # Ash `storage_type/1` results → corresponding Ash type module, used to derive
  # a schema for hand-rolled custom types that match nothing else. Only
  # storage types with an unambiguous JSON wire form are listed; anything else
  # resolves to the formatter's `any_schema()`.
  @storage_to_ash_module %{
    boolean: Ash.Type.Boolean,
    uuid: Ash.Type.UUID,
    binary_id: Ash.Type.UUID,
    date: Ash.Type.Date,
    time: Ash.Type.Time,
    time_usec: Ash.Type.TimeUsec,
    naive_datetime: Ash.Type.NaiveDatetime,
    utc_datetime: Ash.Type.UtcDatetime,
    utc_datetime_usec: Ash.Type.UtcDatetimeUsec,
    decimal: Ash.Type.Decimal,
    binary: Ash.Type.Binary
  }

  # ─────────────────────────────────────────────────────────────────
  # Core Type Mapping (dispatches on %Ash.Info.Manifest.Type{})
  # ─────────────────────────────────────────────────────────────────

  # Recursive dispatch — assumes input is already an `%Ash.Info.Manifest.Type{}`.
  # Strings enforce non-emptiness whenever their folded constraints carry
  # `allow_empty?: false` (the Ash string default), mirroring what the server
  # accepts — independent of the field's nilability.
  #
  # Options:
  #
  #   * `custom_fields?` is true for a member of a declared custom type's
  #     definition: a scalar entry's base mapping then uses the member's own
  #     constraints. It follows arrays, and nested containers set their own.
  #   * `lazy?` defers references to resource schemas (`wrap_lazy/1`), for the
  #     named custom-type schemas, which come before the resource schemas. It
  #     follows every nested type.
  defp map_spec_type(formatter, type_info, opts \\ [])

  defp map_spec_type(_formatter, nil, _opts), do: nil

  defp map_spec_type(formatter, %SpecType{} = type_info, opts) do
    case type_info.kind do
      kind when kind in [:string, :ci_string] ->
        constraints = type_info.constraints || []
        formatter.format_string(constraints, require_non_empty?(constraints))

      :integer ->
        formatter.format_integer(type_info.constraints || [])

      :float ->
        formatter.format_float(type_info.constraints || [])

      :atom ->
        # Atom without `one_of` (which becomes :enum). Plain string.
        formatter.format_string([], false)

      :enum ->
        format_enum_values(formatter, type_info.values || [])

      :array ->
        # Item constraints already live on `item_type`; `type_info.constraints`
        # carries the array's own cardinality (`min_length`/`max_length`), which
        # the formatter renders alongside the item schema.
        inner = map_spec_type(formatter, type_info.item_type, opts) || formatter.any_schema()

        inner =
          if TypeMapper.nil_items?(type_info, :input),
            do: formatter.wrap_nullable(inner),
            else: inner

        formatter.format_array(inner, type_info.constraints || [])

      :union ->
        map_spec_union(formatter, type_info, opts)

      kind when kind in [:resource, :embedded_resource] ->
        map_resource_ref(formatter, SpecType.effective_resource(type_info), opts)

      kind when kind in [:map, :keyword, :tuple, :struct] ->
        map_typed_container(formatter, type_info, opts)

      :type_ref ->
        map_type_ref(formatter, type_info, opts)

      :unknown ->
        map_unknown_module(formatter, type_info, Keyword.get(opts, :custom_fields?, false))

      _primitive_kind ->
        lookup_primitive(formatter, type_info)
    end
  end

  # A named type: its entry's replacement, else the definition's named
  # custom-type schema, else the definition inline.
  defp map_type_ref(formatter, %SpecType{} = type_info, opts) do
    with nil <- map_entry_schema(formatter, type_info) do
      definition = Introspection.named_type_definition(type_info.module)

      custom_type_schema_name(formatter, definition) ||
        map_spec_type(formatter, definition, nested_opts(opts))
    end
  end

  # The options a nested type inherits: `custom_fields?` is the container's.
  defp nested_opts(opts), do: Keyword.take(opts, [:lazy?])

  # Leaf lookup, mirroring the precedence `TypeMapper.map_type/3` documents:
  # the type's own module wins over the kind table. `kind` is a coarse bucket
  # while `module` is the precise identity — Ash files several distinct builtins
  # under `kind: :term` (`Term`, `File`, `Function`, `Vector`), so resolving by
  # kind alone collapses them all onto `Ash.Type.Term`.
  defp lookup_primitive(formatter, %SpecType{module: module, kind: kind}) do
    cond do
      module && Map.has_key?(formatter.simple_primitives(), module) ->
        Map.get(formatter.simple_primitives(), module)

      (mapped_module = Map.get(@kind_to_ash_module, kind)) != nil ->
        Map.get(formatter.simple_primitives(), mapped_module, formatter.any_schema())

      true ->
        formatter.any_schema()
    end
  end

  # A declared custom type's `map` entry (the manifest's, else the built-in)
  # replaces the object of its fields with its `zod` / `valibot`, when it has
  # one for this formatter's library. A NewType that inherits its subtype's
  # fields (no entry or `typescript_fields/0` of its own) inherits its
  # subtype's entry too.
  defp map_entry_schema(formatter, %SpecType{module: module} = type_info) do
    case CustomTypes.map_entry(module, &Custom.custom_type_entry(nil, &1)) do
      %MapType{} = entry -> CustomTypes.mapping(entry, formatter.library(), type_info.constraints)
      nil -> nil
    end
  end

  # Handles `:unknown` kinds — hand-rolled `use Ash.Type` modules:
  #
  #   1. a `scalar` entry in the manifest's `custom_types` section;
  #   2. the formatter's `simple_primitives`;
  #   3. a built-in `scalar` entry (`AshTypescript.CustomTypes.Builtin`);
  #   4. for a type with `typescript_type/0`, a schema derived from its
  #      `storage_type/1` rather than a flat string — a custom type storing
  #      `:integer` validates as a number, not as text.
  #
  # An `Ash.Type.NewType` resolves to its subtype's kind (or a `:type_ref`)
  # and carries its declared constraints through the normal dispatch, so it
  # never lands here. `typescript_type/0` has no schema counterpart, so it
  # doesn't replace a built-in's schema.
  defp map_unknown_module(formatter, %SpecType{module: module} = type_info, custom_fields?) do
    cond do
      match?(%Scalar{}, entry = Custom.declared_custom_type(nil, module)) ->
        scalar_schema(formatter, entry, type_info, custom_fields?)

      module && Map.has_key?(formatter.simple_primitives(), module) ->
        Map.get(formatter.simple_primitives(), module)

      match?(%Scalar{}, entry = Custom.builtin_custom_type(nil, module)) ->
        scalar_schema(formatter, entry, type_info, custom_fields?)

      module && Introspection.is_custom_type?(module) ->
        storage_derived_schema(formatter, module)

      true ->
        formatter.any_schema()
    end
  end

  # The entry's `zod` / `valibot` (an MFA gets the node's constraints), else
  # its base type with the entry's constraints, or the node's for a member of
  # a declared custom type (whose definition carries them merged).
  defp scalar_schema(formatter, %Scalar{} = entry, type_info, custom_fields?) do
    case CustomTypes.mapping(entry, formatter.library(), type_info.constraints) do
      nil ->
        map_spec_type(
          formatter,
          CustomTypes.base_type(entry, type_info.constraints, custom_fields?)
        )

      schema ->
        schema
    end
  end

  # Derives a schema from the type's Ash storage type. Unrecognized storage
  # falls through to the permissive `any_schema()` rather than guessing — a
  # wrong schema rejects valid data, which is worse than not validating.
  defp storage_derived_schema(formatter, module) do
    storage_schema(formatter, Ash.Type.storage_type(module))
  rescue
    _ -> formatter.any_schema()
  end

  defp storage_schema(formatter, {:array, inner}),
    do: formatter.format_array(storage_schema(formatter, inner), [])

  defp storage_schema(formatter, :integer), do: formatter.format_integer([])
  defp storage_schema(formatter, :float), do: formatter.format_float([])

  defp storage_schema(formatter, storage) when storage in [:string, :ci_string, :atom],
    do: formatter.format_string([], false)

  defp storage_schema(formatter, storage) when storage in [:map, :jsonb],
    do: formatter.wrap_record()

  defp storage_schema(formatter, storage) do
    case Map.get(@storage_to_ash_module, storage) do
      nil -> formatter.any_schema()
      mapped -> Map.get(formatter.simple_primitives(), mapped, formatter.any_schema())
    end
  end

  # ─────────────────────────────────────────────────────────────────
  # Public API — type resolution
  # ─────────────────────────────────────────────────────────────────

  @doc """
  Maps a type-bearing spec input to a schema string.

  Accepted shapes (all `%Ash.Info.Manifest.*{}`):
  - `%Ash.Info.Manifest.Type{}` — the canonical spec form
  - `%Ash.Info.Manifest.Argument{}` / `%Ash.Info.Manifest.Field{}` — anything with a
    `:type` field carrying a `%Ash.Info.Manifest.Type{}`

  Callers must feed spec data. Raw Ash types (atom modules, `{:array, _}`
  tuples, `%{type: SomeType, constraints: [...]}` shapes) are no longer
  accepted; resolve via `Ash.Info.Manifest.Generator.TypeResolver.resolve/2` first.

  Non-empty enforcement for string types is constraint-driven: whenever the
  string's folded constraints carry `allow_empty?: false` (the Ash default),
  the schema gets an effective min-length 1 (unless an explicit `:min_length`
  is set) — matching server-side validation regardless of the field's
  nilability. Strings with `allow_empty?: true` stay unconstrained. This
  applies uniformly, including nested string fields inside typed containers.
  """
  def get_type(formatter, type_input, context \\ nil)

  def get_type(formatter, %SpecType{} = type_info, _context) do
    map_spec_type(formatter, type_info)
  end

  def get_type(formatter, %{type: %SpecType{} = type_info}, _context) do
    map_spec_type(formatter, type_info)
  end

  # Ash strings default to `allow_empty?: false`, and the manifest folds that
  # default into every resolved string type's constraints. Only an explicit
  # `allow_empty?: false` triggers enforcement so that non-Ash-string contexts
  # (atoms rendered as strings, constraint-less inputs) stay unconstrained.
  defp require_non_empty?(constraints) do
    Keyword.get(constraints, :allow_empty?) == false
  end

  @doc """
  Computes the effective minimum length for a string schema.

  Shared by the Zod and Valibot formatters so the rule cannot drift: an
  explicit `:min_length` replaces the implicit non-empty minimum — but when
  the string is non-empty (`allow_empty?: false`), the minimum is floored at
  1, since the server nulls `""` regardless of a declared `min_length: 0`.
  Returns `nil` when no minimum applies.
  """
  def effective_min_length(constraints, require_non_empty) do
    min_length = Keyword.get(constraints, :min_length)

    if require_non_empty do
      max(min_length || 1, 1)
    else
      min_length
    end
  end

  # ─────────────────────────────────────────────────────────────────
  # Public API — schema generation
  # ─────────────────────────────────────────────────────────────────

  @doc """
  Whether an RPC action gets an input schema at all.

  An action with no inputs produces no schema, so anything that advertises or
  re-exports a schema name must ask this first — otherwise it points consumers
  at an export that does not exist.
  """
  def action_has_schema?(action) do
    ActionIntrospection.action_input_type(action) != :none
  end

  @doc """
  Returns the exported schema constant name for an RPC action's input.

  Single source of truth for the name — used by `generate_action_schema/4` (the
  export itself), the namespace re-export collection, and both manifests, so
  they cannot drift from the configured `*_schema_suffix`. `output_formatter`
  defaults to the configured `AshTypescript.output_field_formatter()`.
  """
  def action_schema_name(
        formatter,
        rpc_action_name,
        output_formatter \\ AshTypescript.output_field_formatter()
      ) do
    AshTypescript.FieldFormatter.format_field_name(
      "#{rpc_action_name}#{formatter.schema_suffix()}",
      output_formatter
    )
  end

  @doc """
  Generates a schema definition for an RPC action's input.
  Returns an empty string when the action has no input.
  """
  def generate_action_schema(formatter, resource, action, rpc_action_name) do
    if action_has_schema?(action) do
      schema_name = action_schema_name(formatter, rpc_action_name)

      field_defs =
        Enum.map(action.inputs, &process_input_field(formatter, resource, action, &1))

      field_lines = Enum.map(field_defs, fn {name, type} -> "  #{name}: #{type}," end)
      kw = formatter.library_prefix()

      """
      export const #{schema_name} = #{kw}.object({
      #{Enum.join(field_lines, "\n")}
      });
      """
    else
      ""
    end
  end

  @doc """
  Generates schemas for a list of resources (embedded resources, struct args).
  Returns an empty string when generation is disabled or the list is empty.

  Every resource must be in the manifest (`AshTypescript.resource_lookup/0`,
  `AshTypescript.with_manifest/2` applies), since field names come from its
  decoration; a missing one raises `ArgumentError`.

  Each schema follows the schemas it references, except the schemas on a
  cycle (`recursive_resources/2`): those are lazy (`wrap_lazy/1`) and cast
  to the resource's input type (`schema_type/1`), so they can reference
  themselves and schemas declared after them.
  """
  def generate_schemas_for_resources(formatter, resources) do
    if formatter.generate_schemas_enabled?() and resources != [] do
      uniq_resources = Enum.uniq(resources)
      resource_lookup = manifest_lookup!(uniq_resources)

      {sorted, recursive} = sort_resource_schemas(uniq_resources, formatter, resource_lookup)

      schemas =
        Enum.map_join(sorted, "\n\n", fn resource ->
          generate_schema_impl(formatter, resource, resource_lookup, resource in recursive)
        end)

      """
      // ============================
      // #{formatter.section_header()}
      // ============================

      #{schemas}
      """
    else
      ""
    end
  end

  @doc """
  The resources among `resources` whose schemas are on a cycle of the schema
  dependency graph (an embedded resource containing itself, or resources
  containing each other), which `generate_schemas_for_resources/2` renders
  lazily. Each such schema is cast to the resource's TypeScript input type
  (`AshTypescript.Codegen.Helpers.resource_input_type_name/1`), so the schema
  file imports them from the types file.
  """
  @spec recursive_resources(module(), [module()]) :: [module()]
  def recursive_resources(formatter, resources) do
    if formatter.generate_schemas_enabled?() and resources != [] do
      uniq_resources = Enum.uniq(resources)
      resource_lookup = manifest_lookup!(uniq_resources)

      uniq_resources
      |> resource_deps_map(formatter, resource_lookup)
      |> cyclic_nodes()
      |> Enum.sort_by(&inspect/1)
    else
      []
    end
  end

  @doc """
  The name of an aliased type's named schema for `formatter`'s library: its
  TypeScript alias followed by the configured `schema_suffix/0`
  (`MoneyZodSchema`). `nil` when it has none: a `zod` / `valibot`
  replacement, a definition that reaches a non-embedded resource
  (`AshTypescript.Codegen.CustomTypeAliases.reaches_resource?/1`: such a
  resource has no schema to reference), or one without an alias
  (`AshTypescript.Codegen.CustomTypeAliases.plain_name/1`: neither a declared
  custom type nor an aliased field-bearing NewType).
  """
  @spec custom_type_schema_name(module(), SpecType.t()) :: String.t() | nil
  def custom_type_schema_name(formatter, %SpecType{} = definition) do
    name = CustomTypeAliases.plain_name(definition)

    cond do
      is_nil(name) -> nil
      is_nil(Map.fetch!(Custom.type_alias_names(definition), formatter.library())) -> nil
      CustomTypeAliases.reaches_resource?(definition) -> nil
      true -> name <> formatter.schema_suffix()
    end
  end

  @doc """
  The named custom-type schemas for `formatter`, as `%{schema_name => module}`.
  """
  @spec custom_type_schema_names(module()) :: %{String.t() => module()}
  def custom_type_schema_names(formatter) do
    formatter
    |> custom_type_schema_definitions()
    |> Map.new(fn {name, definition} -> {name, definition.module} end)
  end

  @doc """
  Generates the named schemas of the aliased types (declared custom types and
  aliased field-bearing NewTypes with a schema name,
  `custom_type_schema_name/2`), under a "Schemas for Custom Types" section
  header. Returns `""` when there are none.

  The section goes before the resource schemas, so every later schema can
  reference the names. Each schema follows the named schemas its fields
  reference (Kahn's algorithm, ties by name); references to resource schemas
  are deferred with `wrap_lazy/1`. Named schemas that reference each other in
  a cycle throw `{:error, message}`
  (`AshTypescript.Codegen.CustomTypeAliases.recursion_message/1`); codegen
  rejects recursive aliased types before rendering any schema
  (`CustomTypeAliases.check_recursive_types!/0`).

  With `resources?: false` (codegen without RPC output, which emits no
  resource schemas), definitions that reach a resource or an embedded
  resource are left out: their schemas would reference resource schemas the
  file doesn't have, and nothing uses them there (route arguments are plain
  data). Leaving one out never strands another, since a definition reaches
  what the definitions it references reach.

  Definitions are read from the configured manifest
  (`AshTypescript.with_manifest/2` applies).
  """
  @spec generate_custom_type_schemas(module(), keyword()) :: String.t()
  def generate_custom_type_schemas(formatter, opts \\ []) do
    definitions =
      if Keyword.get(opts, :resources?, true) do
        custom_type_schema_definitions(formatter)
      else
        Enum.reject(custom_type_schema_definitions(formatter), fn {_name, definition} ->
          CustomTypeAliases.reaches_any_resource?(definition)
        end)
      end

    case definitions do
      [] ->
        ""

      named ->
        schemas =
          named
          |> sort_custom_type_schemas(formatter)
          |> Enum.map_join("\n", fn {name, definition} ->
            "export const #{name} = #{map_spec_type(formatter, definition, lazy?: true)};"
          end)

        """
        // ============================
        // #{formatter.library_name()} Schemas for Custom Types
        // ============================

        #{schemas}
        """
    end
  end

  defp custom_type_schema_definitions(formatter) do
    AshTypescript.manifest().types
    |> Enum.flat_map(fn definition ->
      case custom_type_schema_name(formatter, definition) do
        nil -> []
        name -> [{name, definition}]
      end
    end)
  end

  defp sort_custom_type_schemas(named, formatter) do
    by_module =
      Map.new(named, fn {name, definition} -> {definition.module, {name, definition}} end)

    modules = Map.keys(by_module)

    deps_map =
      Map.new(named, fn {_name, definition} ->
        {definition.module, custom_type_schema_deps(formatter, definition, by_module)}
      end)

    {sorted, remaining} = kahns_sort(modules, deps_map, &elem(Map.fetch!(by_module, &1), 0))

    if MapSet.size(remaining) == 0 do
      Enum.map(sorted, &Map.fetch!(by_module, &1))
    else
      throw({:error, CustomTypeAliases.recursion_message(remaining)})
    end
  end

  # The named custom-type schemas a definition's fields reference, through
  # arrays, union members, inline typed containers and inline (unnamed)
  # named types. Resource schemas aren't dependencies: they're referenced
  # lazily. A recursion through a named schema ends at its name; one among
  # inline types only would not terminate when rendered either.
  defp custom_type_schema_deps(formatter, %SpecType{} = definition, by_module) do
    definition
    |> SpecType.get_fields()
    |> Enum.flat_map(&schema_deps(formatter, &1.type, by_module))
    |> Enum.uniq()
  end

  defp schema_deps(formatter, %SpecType{kind: :type_ref, module: module} = type, by_module) do
    cond do
      map_entry_schema(formatter, type) != nil -> []
      Map.has_key?(by_module, module) -> [module]
      true -> schema_deps(formatter, Introspection.named_type_definition(module), by_module)
    end
  end

  defp schema_deps(formatter, %SpecType{kind: :array, item_type: item}, by_module),
    do: schema_deps(formatter, item, by_module)

  defp schema_deps(formatter, %SpecType{kind: :union} = union, by_module),
    do: Enum.flat_map(union.members || [], &schema_deps(formatter, &1.type, by_module))

  defp schema_deps(formatter, %SpecType{kind: kind} = container, by_module)
       when kind in [:map, :keyword, :tuple, :struct] do
    container
    |> SpecType.get_fields()
    |> Enum.flat_map(&schema_deps(formatter, &1.type, by_module))
  end

  defp schema_deps(_formatter, _type, _by_module), do: []

  defp manifest_lookup!(resources) do
    lookup = AshTypescript.resource_lookup()

    case Enum.reject(resources, &Map.has_key?(lookup, &1)) do
      [] ->
        lookup

      missing ->
        raise ArgumentError,
              "resources #{inspect(missing)} are not in the manifest; schemas are named " <>
                "from decorated manifest resources only"
    end
  end

  # ─────────────────────────────────────────────────────────────────
  # Regex utilities (shared by both formatters)
  # ─────────────────────────────────────────────────────────────────

  @js_flags %{caseless: "i", multiline: "m", dotall: "s"}
  @option_letters %{extended: "x", unicode: "u", ucp: "u", ungreedy: "U", firstline: "f"}

  @pcre_only_constructs [
    ~r/\(\?<[!=]/,
    ~r/[*+?]\+/,
    ~r/\(\?>/,
    ~r/\(\?P</,
    ~r/\(\?[imsxADSUXJ]/,
    ~r/\(\?R\)/,
    ~r/\(\?[0-9]/,
    ~r/\(\?\([^)]+\)/
  ]

  # Escapes JavaScript reads as PCRE does: class escapes, control characters
  # and backreferences. Escaped punctuation is kept too; `\xHH`, `\A` and `\z`
  # are handled on their own.
  @kept_escapes ~c"dDwWsSbBnrtfv123456789"
  @hex_digits ~c"0123456789abcdefABCDEF"

  @doc """
  The JavaScript regex literal (`/source/flags`) for a `match` constraint, or
  `{:skip, reason}` when JavaScript would read it differently: only the `i`,
  `m` and `s` options, escapes JavaScript reads the same way, and `\\A` / `\\z`
  (as `^` / `$`, without `m`) are translated; an unescaped `/` is escaped.
  """
  @spec js_regex(Regex.t()) :: {:ok, String.t()} | {:skip, String.t()}
  def js_regex(%Regex{} = regex) do
    opts = Regex.opts(regex)
    source = Regex.source(regex)

    with :ok <- check_options(opts),
         :ok <- check_constructs(source),
         {:ok, translated} <- translate_source(source, :multiline in opts) do
      flags = for opt <- [:caseless, :multiline, :dotall], opt in opts, do: @js_flags[opt]
      {:ok, "/#{translated}/#{Enum.join(flags)}"}
    end
  end

  @doc """
  `js_regex/1` of a `match` constraint value (a regex or a `Spark.Regex` cache
  tuple); `nil` when there is none.
  """
  @spec js_match(term()) :: {:ok, String.t()} | {:skip, String.t()} | nil
  def js_match(%Regex{} = regex), do: js_regex(regex)

  def js_match({Spark.Regex, :cache, [pattern, opts]}),
    do: js_regex(Spark.Regex.cache(pattern, opts))

  def js_match(_other), do: nil

  @doc """
  A numeric constraint as a JavaScript number literal: floats in their shortest
  round-trip form (`1.0e-11`, never rounded), integers as they are.
  """
  @spec js_number(number() | term()) :: String.t()
  def js_number(value) when is_float(value), do: Float.to_string(value)
  def js_number(value), do: to_string(value)

  @doc "The comment a schema carries in place of a `match` constraint it skips."
  @spec skipped_regex_comment(String.t()) :: String.t()
  def skipped_regex_comment(reason),
    do: "/* match constraint checked on the server only: #{reason} */"

  # Elixir's `s` option also sets `{:newline, :anycrlf}`, which comes with it.
  defp check_options(opts) do
    case Enum.reject(opts, &(Map.has_key?(@js_flags, &1) or &1 == {:newline, :anycrlf})) do
      [] -> :ok
      [opt | _] -> {:skip, "the #{Map.get(@option_letters, opt, inspect(opt))} option"}
    end
  end

  defp check_constructs(source) do
    if Enum.any?(@pcre_only_constructs, &Regex.match?(&1, source)),
      do: {:skip, "a PCRE-only construct"},
      else: :ok
  end

  defp translate_source(source, multiline?), do: translate(source, multiline?, [])

  defp translate("", _multiline?, acc), do: {:ok, acc |> Enum.reverse() |> IO.iodata_to_binary()}

  defp translate("/" <> rest, m, acc), do: translate(rest, m, ["\\/" | acc])

  defp translate(<<"\\x", a, b, rest::binary>>, m, acc)
       when a in @hex_digits and b in @hex_digits,
       do: translate(rest, m, [<<"\\x", a, b>> | acc])

  defp translate("\\x{" <> _, _m, _acc), do: {:skip, "the escape \\x{"}

  defp translate(<<"\\", c, _rest::binary>>, true, _acc) when c in [?A, ?z],
    do: {:skip, "the escape \\#{<<c>>} under the m option"}

  defp translate("\\A" <> rest, m, acc), do: translate(rest, m, ["^" | acc])
  defp translate("\\z" <> rest, m, acc), do: translate(rest, m, ["$" | acc])

  defp translate(<<"\\", c, rest::binary>>, m, acc)
       when c in @kept_escapes or not (c in ?a..?z or c in ?A..?Z or c in ?0..?9),
       do: translate(rest, m, [<<"\\", c>> | acc])

  defp translate(<<"\\", c, _rest::binary>>, _m, _acc), do: {:skip, "the escape \\#{<<c>>}"}

  defp translate(<<c::utf8, rest::binary>>, m, acc), do: translate(rest, m, [<<c::utf8>> | acc])

  # ─────────────────────────────────────────────────────────────────
  # Private — type-specific dispatch
  # ─────────────────────────────────────────────────────────────────

  defp map_typed_container(formatter, %SpecType{} = type_info, opts) do
    fields = SpecType.get_fields(type_info)

    cond do
      fields != [] ->
        build_object_from_fields(formatter, type_info, fields, opts)

      # A struct `instance_of` a resource is a `:resource` or
      # `:embedded_resource` node in the manifest, never `:struct`.
      type_info.kind == :struct and type_info.instance_of != nil ->
        formatter.wrap_object("")

      true ->
        formatter.wrap_record()
    end
  end

  defp map_resource_ref(formatter, resource, opts) do
    resource_name = CodegenHelpers.build_resource_type_name(resource)
    name = "#{resource_name}#{formatter.schema_suffix()}"

    if Keyword.get(opts, :lazy?, false), do: formatter.wrap_lazy(name), else: name
  end

  defp format_enum_values(formatter, values) do
    enum_values =
      values
      |> Enum.sort_by(&to_string/1)
      |> Enum.map_join(", ", &"\"#{to_string(&1)}\"")

    formatter.format_enum(enum_values)
  end

  # ─────────────────────────────────────────────────────────────────
  # Private — object / union builders (spec-typed)
  # ─────────────────────────────────────────────────────────────────

  # Field names come from the container's decoration.
  defp build_object_from_fields(formatter, %SpecType{} = container, fields, opts) do
    field_opts =
      [custom_fields?: AshRpc.Manifest.Custom.custom_type?(container)] ++ nested_opts(opts)

    field_schemas =
      Enum.map_join(fields, ", ", fn %{
                                       name: field_name,
                                       type: %SpecType{} = field_type,
                                       allow_nil?: allow_nil
                                     } ->
        schema_type = map_spec_type(formatter, field_type, field_opts)
        schema_type = maybe_wrap_nullable_optional(formatter, schema_type, allow_nil, allow_nil)

        "#{ClientNames.type_field(container, field_name)}: #{schema_type}"
      end)

    formatter.wrap_object(field_schemas)
  end

  defp map_spec_union(formatter, %SpecType{} = union, opts) do
    case union.members || [] do
      [] ->
        formatter.any_schema()

      members ->
        union_schemas =
          Enum.map_join(members, ", ", fn %{name: name, type: %SpecType{} = type} ->
            formatted_name = ClientNames.union_member(union, name)
            schema_type = map_spec_type(formatter, type, nested_opts(opts))
            formatter.wrap_object("#{formatted_name}: #{schema_type}")
          end)

        formatter.wrap_union(union_schemas)
    end
  end

  # ─────────────────────────────────────────────────────────────────
  # Private — field processing
  # ─────────────────────────────────────────────────────────────────

  defp process_input_field(formatter, resource, action, input) do
    formatted_name = ClientNames.action_input(resource, action, input.name)

    compose_input_field(formatter, formatted_name, input, input.allow_nil?, not input.required?)
  end

  @doc """
  Composes a single input-field schema entry: resolves the field's type
  through the formatter, then wraps nullable/optional.

  This is the one place that knows how "input argument -> schema field"
  works — shared by RPC action input schemas (above) and typed-controller
  route argument schemas (`RouteRenderer`), so the two surfaces cannot drift.
  """
  def compose_input_field(formatter, formatted_name, input, nullable?, omittable?) do
    schema_type = get_type(formatter, input)
    schema_type = maybe_wrap_nullable_optional(formatter, schema_type, nullable?, omittable?)
    {formatted_name, schema_type}
  end

  @doc """
  Wraps a schema string with `wrap_nullable` (innermost) and/or `wrap_optional`
  (outermost) based on the two booleans, using the given formatter.
  """
  def maybe_wrap_nullable_optional(formatter, schema, nullable?, omittable?) do
    schema = if nullable?, do: formatter.wrap_nullable(schema), else: schema
    if omittable?, do: formatter.wrap_optional(schema), else: schema
  end

  # ─────────────────────────────────────────────────────────────────
  # Private — resource schema generation
  # ─────────────────────────────────────────────────────────────────

  defp generate_schema_impl(formatter, resource, resource_lookup, recursive?) do
    resource_name = CodegenHelpers.build_resource_type_name(resource)
    schema_name = "#{resource_name}#{formatter.schema_suffix()}"
    kw = formatter.library_prefix()
    api_resource = Ash.Info.Manifest.get_resource!(resource_lookup, resource)

    fields =
      api_resource
      |> Ash.Info.Manifest.Resource.fields_by_kind(:attribute)
      |> Enum.map_join("\n", fn attr ->
        formatted_name = ClientNames.resource_field(api_resource, attr.name)
        schema_type = get_type(formatter, attr)
        nullable = attr.allow_nil?
        omittable = attr.allow_nil? || attr.has_default?
        schema_type = maybe_wrap_nullable_optional(formatter, schema_type, nullable, omittable)

        "  #{formatted_name}: #{schema_type},"
      end)

    if recursive? do
      schema_type = formatter.schema_type(CodegenHelpers.resource_input_type_name(resource))

      """
      export const #{schema_name} = #{formatter.wrap_lazy("#{kw}.object({\n#{fields}\n})")} as #{schema_type};
      """
    else
      """
      export const #{schema_name} = #{kw}.object({
      #{fields}
      });
      """
    end
  end

  # ─────────────────────────────────────────────────────────────────
  # Private — topological sort (Kahn's algorithm)
  # ─────────────────────────────────────────────────────────────────

  # Returns `{sorted, recursive}`. A schema on a cycle references its
  # dependencies lazily, so it has none for the sort: it can be declared
  # before them, and everything else follows it.
  defp sort_resource_schemas(resources, formatter, resource_lookup) do
    deps_map = resource_deps_map(resources, formatter, resource_lookup)
    recursive = cyclic_nodes(deps_map)

    eager_deps =
      Map.new(deps_map, fn {node, deps} -> {node, eager_deps(node, deps, recursive)} end)

    # No dependency of a node on a cycle is left, so every node is sorted.
    {sorted, _remaining} = kahns_sort(resources, eager_deps, &inspect/1)

    {sorted, recursive}
  end

  defp eager_deps(node, deps, recursive),
    do: if(MapSet.member?(recursive, node), do: [], else: deps)

  defp resource_deps_map(resources, formatter, resource_lookup) do
    resource_set = MapSet.new(resources)

    Map.new(resources, fn resource ->
      {resource, find_resource_dependencies(formatter, resource, resource_set, resource_lookup)}
    end)
  end

  # The nodes that reach themselves through their dependencies.
  defp cyclic_nodes(deps_map) do
    deps_map
    |> Map.keys()
    |> Enum.filter(&Map.has_key?(reachable(Map.fetch!(deps_map, &1), deps_map, %{}), &1))
    |> MapSet.new()
  end

  # The nodes reachable from `nodes`, as the keys of `seen` (a plain map:
  # dialyzer flags a `MapSet` threaded through this recursion as opaque).
  defp reachable([], _deps_map, seen), do: seen

  defp reachable([node | rest], deps_map, seen) do
    if Map.has_key?(seen, node) do
      reachable(rest, deps_map, seen)
    else
      reachable(Map.get(deps_map, node, []) ++ rest, deps_map, Map.put(seen, node, true))
    end
  end

  # Returns `{sorted, remaining}`: `remaining` is non-empty when there's a
  # cycle. Nodes that become ready together are ordered by `sort_key`.
  defp kahns_sort(nodes, deps_map, sort_key) do
    do_kahns_sort([], MapSet.new(nodes), deps_map, sort_key)
  end

  defp do_kahns_sort(sorted, remaining, deps_map, sort_key) do
    ready =
      remaining
      |> Enum.filter(fn node ->
        deps = Map.get(deps_map, node, [])
        Enum.all?(deps, fn dep -> not MapSet.member?(remaining, dep) end)
      end)
      |> Enum.sort_by(sort_key)

    case ready do
      [] ->
        {sorted, remaining}

      _ ->
        new_remaining = Enum.reduce(ready, remaining, &MapSet.delete(&2, &1))
        do_kahns_sort(sorted ++ ready, new_remaining, deps_map, sort_key)
    end
  end

  defp find_resource_dependencies(formatter, resource, resource_set, resource_lookup) do
    api_resource = Ash.Info.Manifest.get_resource!(resource_lookup, resource)

    api_resource
    |> Ash.Info.Manifest.Resource.fields_by_kind(:attribute)
    |> Enum.flat_map(&resource_deps(formatter, &1.type, resource_set, %{}))
    |> Enum.uniq()
  end

  # The resource schemas (those in `resource_set`) a type references eagerly:
  # through arrays, union members, inline typed containers and inline
  # (unnamed) named types. A named custom-type schema references resources
  # lazily, so the walk stops at one. `named` guards recursive named types: the
  # modules being expanded, as the keys of a plain map (dialyzer flags a
  # `MapSet` threaded through this recursion as opaque).
  defp resource_deps(formatter, %SpecType{kind: :array, item_type: item}, set, named),
    do: resource_deps(formatter, item, set, named)

  defp resource_deps(_formatter, %SpecType{kind: kind} = type, set, _named)
       when kind in [:embedded_resource, :resource],
       do: in_set(SpecType.effective_resource(type), set)

  defp resource_deps(formatter, %SpecType{kind: :union} = union, set, named),
    do: Enum.flat_map(union.members || [], &resource_deps(formatter, &1.type, set, named))

  defp resource_deps(formatter, %SpecType{kind: kind} = container, set, named)
       when kind in [:map, :keyword, :tuple, :struct],
       do: field_resource_deps(formatter, container, set, named)

  defp resource_deps(formatter, %SpecType{kind: :type_ref, module: module} = type, set, named) do
    definition = Introspection.named_type_definition(module)

    cond do
      Map.has_key?(named, module) -> []
      map_entry_schema(formatter, type) != nil -> []
      custom_type_schema_name(formatter, definition) != nil -> []
      true -> resource_deps(formatter, definition, set, Map.put(named, module, true))
    end
  end

  defp resource_deps(_formatter, _type, _set, _named), do: []

  defp field_resource_deps(formatter, %SpecType{} = container, set, named) do
    container
    |> SpecType.get_fields()
    |> Enum.flat_map(&resource_deps(formatter, &1.type, set, named))
  end

  defp in_set(module, set), do: if(MapSet.member?(set, module), do: [module], else: [])
end
