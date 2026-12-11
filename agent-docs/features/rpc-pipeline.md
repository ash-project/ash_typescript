<!--
SPDX-FileCopyrightText: 2025 Torkild G. Kjevik

SPDX-License-Identifier: MIT
-->

# RPC Pipeline Architecture

## Overview

The RPC system uses a clean four-stage pipeline architecture focused on performance, strict validation, and clear separation of concerns.

## Four-Stage Pipeline

### Stage 1: Parse Request (`Pipeline.parse_request/4`)

**Purpose**: Parse and validate input with fail-fast approach

The 4th argument is `opts \\ []`, currently only `validation_mode?: true` (used by
`Rpc.validate_action/3`). `parse_request/3` remains valid.

**Key Operations**:
- Discover the entrypoint from the manifest's `rpc_action_lookup`/`typed_query_lookup`
  (`discover_action/2` ignores `otp_app` — everything comes from the manifest)
- Validate required parameters based on action type
- Process requested fields through `RequestedFieldsProcessor`
- Parse action input, pagination, and other parameters
- Build `Request` struct with all validated data

**Returns**: `{:ok, Request.t()}` or `{:error, reason}`

```elixir
# Key validation: Different action types have different requirements
# Read, Create, Update actions require 'fields' parameter
# Destroy actions do not require 'fields' parameter
```

### Stage 2: Execute Ash Action (`Pipeline.execute_ash_action/1`)

**Purpose**: Execute Ash operations using the parsed request

**Key Operations**:
- Build appropriate Ash query/changeset based on action type
- Apply select and load statements from field processing
- Handle different action types:
  - `:read` - Including special handling for get-style actions
  - `:create` - Create new resources
  - `:update` - Update existing resources
  - `:destroy` - Delete resources
  - `:action` - Generic actions with custom returns

**Returns**: Raw Ash result or `{:error, reason}`

### Stage 3: Process Result (`Pipeline.process_result/2`)

**Purpose**: Apply field selection using extraction templates

**Key Operations**:
- Handle different result types:
  - Paginated results (Offset and Keyset)
  - List results
  - Single resource results
  - Primitive values
- Extract only requested fields using `ResultProcessor`
- Handle forbidden fields (returns nil)
- Skip not loaded fields
- Process union types with selective member extraction

**Returns**: `{:ok, filtered_result}` or `{:error, reason}`

### Stage 4: Format Output (`Pipeline.format_output/1`)

**Purpose**: Format for client consumption

**Key Operations**:
- Apply output field formatter (camelCase by default)
- Convert field names recursively through the result via `ValueFormatter`
- Preserve special structures (DateTime, structs, etc.)
- Build final response structure

**Returns**: Formatted response ready for JSON serialization

**Formatting Flow**:
1. `OutputFormatter.format/6` handles top-level data (4 required args + `resource_lookups`, `type_index`)
2. For each field, delegates to `ValueFormatter.format/7` for type-aware recursive formatting
3. Field names are converted according to formatter configuration and manifest decoration
   (`Custom.formatted_field_name/3` for `field_names` DSL mappings)

## Request Data Structure

The `Request` struct flows through the pipeline containing:

```elixir
defstruct [
  :domain,              # The Ash domain module
  :resource,            # The Ash resource module
  :action,              # %Ash.Info.Manifest.Action{} being executed
  :rpc_action,          # The rpc_action / typed_query config
  :entrypoint,          # %Ash.Info.Manifest.Entrypoint{} (carries decoration)
  :tenant,              # Tenant from connection
  :actor,               # Actor from connection
  :context,             # Context map
  :select,              # Fields to select (attributes)
  :load,                # Fields to load (calculations, relationships)
  :extraction_template, # Template for result extraction
  :input,               # Action input parameters
  :identity,            # For update/destroy lookups
  :get_by,              # For get_by-style reads
  :filter,              # For read actions
  :sort,                # For read actions
  :pagination,          # For read actions
  show_metadata: [],    # Resolved exposed metadata fields
  resource_lookups: nil,# Manifest resource lookup map
  type_index: %{}       # Manifest type lookup
]
```

`:entrypoint` is the `%Ash.Info.Manifest.Entrypoint{}` whose `custom.ash_typescript`
decoration supplies load restrictions, metadata config and filter/sort toggles.
`:resource_lookups` / `:type_index` carry the manifest lookups threaded through
field processing and value formatting. There is no `:primary_key` field — update
and destroy lookups use `:identity`, and get-style reads use `:get_by`.

## Field Processing Integration

Field processing is handled by the `RequestedFieldsProcessor` module (entry point/delegator) in Stage 1 (parse_request). The implementation uses a **type-driven recursive dispatch pattern** in `FieldSelector`, mirroring the architecture of `ValueFormatter`.

```elixir
{:ok, {select, load, template}} = RequestedFieldsProcessor.process(
  resource, action.name, requested_fields
)
# select: Attributes to select
# load: Calculations/relationships to load
# template: Extraction template for result processing
```

**Processing Flow**:
1. **Atomizer** - Converts map keys to atoms and applies the resource's `field_names`
   DSL mapping; unmapped strings are *preserved* for downstream reverse-mapping lookup
2. **FieldSelector** - Type-driven dispatch on the `%Ash.Info.Manifest.Type{}` `kind`
   (every handler takes a trailing `manifest` argument):
   - Ash Resources → `select_resource_fields/4`
   - TypedStruct/NewType → `select_typed_struct_fields/4`
   - Typed Map/Struct → `select_typed_map_fields/4` (optional 5th `error_type` arg)
   - Tuple → `select_tuple_fields/4`
   - Union → `select_union_fields/5`
   - Array → Recurse with `item_type`
   - Custom type with declared fields (`CustomTypeFields.declared?/1`), selected by
     sub-field → `select_custom_type_fields/4` (bare stays a primitive)
   - Primitive → Validate no fields requested

### Type-Driven Field Selection

The `FieldSelector` uses a unified type-driven approach where each type is
self-describing. The primary clause matches `%Ash.Info.Manifest.Type{}` and
dispatches on its `kind` — no separate classification step is needed.

```elixir
def select_fields(%Ash.Info.Manifest.Type{} = type_info, _constraints, requested_fields, path, manifest) do
  case type_info.kind do
    :type_ref ->
      full_type = Ash.Info.Manifest.get_type!(AshTypescript.type_lookup(manifest), type_info.module)
      select_fields(full_type, [], requested_fields, path, manifest)

    :array ->
      select_fields(type_info.item_type, [], requested_fields, path, manifest)

    kind when kind in [:resource, :embedded_resource] ->
      select_resource_fields(Type.effective_resource(type_info), requested_fields, path, manifest)

    :union ->
      select_union_fields(type_info, requested_fields, path, "union_attribute", manifest)

    # ... :tuple, :keyword, :struct/:map, :any, and a primitive fallback
  end
end
```

Raw Ash type atoms and `{:array, inner}` tuples are handled by *fallback* clauses
that call `Ash.Info.Manifest.Generator.TypeResolver.resolve/2` and re-dispatch into
the clause above. `Ash.Resource.Info.resource?/1` is not used anywhere in this path.

For resource fields, the selector does a single lookup in the manifest resource's
`fields` map — attributes, calculations and aggregates share one name-keyed map —
then falls back to `relationships`. An unmatched name throws `{:unknown_field, ...}`.

### Unified Field Format

**Breaking change (2025-07-15)**: Complete removal of separate `calculations` parameter. All field selection uses unified format:

```elixir
# All calculations, relationships, and fields specified in a single array.
# Nested selections are MAPS (%{}), not tuples.
fields = [
  "id",
  "title",
  %{"relationship" => ["field"]},
  %{"calculationWithArgs" => %{"args" => %{"prefix" => "x"}, "fields" => ["id"]}}
]
```

### Calculation Syntax Rules

Calculations are classified into three categories based on whether they accept arguments:

1. **`:calculation_with_args`** - Has any arguments defined
   - **Requires** `{ calc: { args: {...}, fields: [...] } }` syntax
   - Even if args have defaults, the `args` key is required

2. **`:calculation_complex`** - No args, but returns complex type (union, embedded, etc.)
   - Can use simple nested syntax: `{ calc: ["field1", ...] }`
   - Same syntax as relationships

3. **`:calculation`** - No args, returns primitive type
   - Just use as a string: `"calcName"`

```elixir
# Classification logic in get_resource_field_info_from_spec/5 (field_selector.ex),
# for a %Ash.Info.Manifest.Field{kind: :calculation}:
category =
  cond do
    has_any_arguments?(field) -> :calculation_with_args
    requires_nested_selection?(type_info, [], manifest) -> :calculation_complex
    true -> :calculation
  end
```

### Nested Relationship Query Options

`has_many`/`many_to_many` relationships accept a query-option envelope inside
field selection:

```elixir
fields = [
  "id",
  %{"comments" => %{
    "page" => %{"limit" => 20, "offset" => 0, "count" => true},
    "filter" => %{"rating" => %{"greaterThan" => 2}},
    "sort" => "-rating",
    "fields" => ["id", "content"]
  }}
]
```

Processing flow:

- **Atomizer**: envelope option values (`page`/`filter`/`sort`/`limit`/`offset`)
  pass through byte-identical — they must not be mangled by `field_names`
  reverse mapping (`envelope_opt_key?/1` short-circuit in `atomizer.ex`).
- **Classification**: `parse_field_request/1` classifies envelope maps via
  `classify_nested_map/1` into `{:with_query_opts, name, opts, fields}`. A
  bare `%{fields: [...]}` map targeted at a relationship is rerouted through
  the same processor (`process_args_or_relationship_envelope/7`).
- **Context map**: the trailing argument threaded through `FieldSelector` is a
  `ctx` map (`%{manifest, enable_filter?, enable_sort?}`). `Pipeline` passes the
  entrypoint's `enable_filter?`/`enable_sort?` via
  `RequestedFieldsProcessor.process/5` opts; bare manifest atoms are still
  accepted and normalized by `to_ctx/1`.
- **Validation** (`validate_query_opts!/7`, ordered): relationship → `:many`
  cardinality → RPC destination → no `args` → `page` vs pagination capability
  (decorated on the manifest relationship by `Manifest.Decorator`, read via
  `Custom.relationship_pagination/1`) → filter gates (flag then `filterable?`)
  → sort gates (flag then `sortable?`) → `page` xor bare `limit`/`offset` →
  non-empty `fields`. Every failure throws a dedicated tuple with a matching
  `ErrorBuilder` clause (`invalid_query_opts`, `filter_not_supported`,
  `sort_not_supported`, `pagination_not_supported`, `invalid_pagination`).
- **Query build**: the load spec becomes `{rel_name, %Ash.Query{}}` — built
  with `Ash.Query.for_read(Custom.relationship_read_action(rel))` plus
  `filter_input`/`sort_input`/`page`/`limit`/`offset` and nested
  select/load. The extraction template is unchanged by the envelope.
- **Load restrictions**: nothing envelope-specific. `allowed_loads`/`denied_loads`
  are enforced inside the field-selection walk (see below), so an envelope's
  nested loads are checked as they are produced — before the `%Ash.Query{}` is
  built, and by the same code as a plain nested load.
- **Result shaping**: nested `%Ash.Page.Offset{}`/`%Ash.Page.Keyset{}` values in
  relationship position are shaped by `ResultProcessor.build_page_map/2` — the
  same function used for top-level pagination, so shapes are identical by
  construction (keyset cursors are nil on empty pages). `ValueFormatter` has a
  page-map clause (type-driven: Relationship + page-map shape) that formats
  keys and results element-wise.

### Top-Level Strictness (0.18)

`validate_top_level_query_params/5` in `pipeline.ex` errors when a top-level
`filter`/`sort`/`page` is present but unusable (non-list read, disabled flag, or
no pagination) — previously these were silently dropped. Absent params never
error; `page: %{}` counts as present. Nested envelopes are unaffected: their
gating is flags-only and handled in the `FieldSelector`.

### Embedded Resources

Embedded resources are dispatched through the same `:resource`/`:embedded_resource`
kind branch as regular resources. The returned `{select, load, template}` triple
carries attribute selection and calculation loads together — there is no special
dual-nature encoding (the old `{:select, _}` / `{:both, _, _}` tuples are gone).

### Custom Types With Declared Fields (0.19.4)

A map-like custom type with declared fields
(`AshTypescript.TypeSystem.CustomTypeFields`, see type-system.md) is selected
like a 0.20 typed map when the request lists sub-fields, and stays a primitive
when it is selected bare. Bare output is untouched: Money still goes through
`format_scalar` (atom keys until JSON encoding), a `storage_type :map` type
through the key-formatting branch, every key included.

**Selection (`FieldSelector`)**:

- `select_fields/5`'s default branch: `[]` → bare (no template); a list on a
  `CustomTypeFields.declared?/1` type → `select_custom_type_fields/4`; anything
  else (a non-list included) keeps the primitive error.
- `select_custom_type_fields/4` resolves each name with
  `CustomTypeFields.resolve_requested/3` under the **output** formatter, so only
  client names select (no input-formatter fallback, as in 0.20); atoms are
  internal names. An unknown name throws `{:unknown_field, f, "map", path}`
  (`unknown_map_field`), or `{:unknown_field, f, "field_constrained_type", path}`
  (`unknown_field`, as a typed struct's) when a declared field has an explicit
  client name, as 0.20 classifies the type; duplicates are checked; a nested
  selection under a (scalar) sub-field fails as a primitive's
  (`invalid_field_selection`, thrown by `reject_scalar_selection!/3` without
  dispatching through `select_fields/5`, since a named type used only in a
  declared field's spec isn't in the type lookup), and an empty one
  (`{ amount: [] }`) selects the sub-field, as 0.20's `select_primitive/3`. It
  returns `{[], [], names}`: the template lists only the selected internal
  names, never `{name, nested}` pairs.
- The resource-level nesting guards use `supports_nesting?/3`
  (`requires_nested_selection?/3` or `CustomTypeFields.declared_or_array?/1`),
  so attributes, calculations and aggregates accept a sub-field list. A
  declared-type calculation is loaded by its bare name; the template extracts
  the sub-fields from the loaded value, as for aggregates.
- A calculation with arguments returning a declared type (or an array of one)
  (`process_calculation_with_args/7`): `{ args }` loads `{name, args}` and
  returns the bare value; `{ args, fields: [...] }` selects the sub-fields
  through `select_fields/5` (`select_custom_type_fields/4` returns no loads, so
  the load stays `{name, args}`) and the template extracts them; `fields: []`
  or a non-list throws `{:requires_field_selection, :calculation, name, path}`
  (0.20's wording). Load restrictions apply as to any calculation.
- Fields and members of typed structs, typed maps, tuples and unions go through
  `select_nested_fields/6`, which rejects an empty list for a declared type
  (`requires_field_selection`) instead of selecting it bare. The resource level
  rejects `{ price: [] }` the same way.
- A generic action returning a declared type (or an array of one) with a
  non-empty template is extracted in `Pipeline.process_result/2` with
  `ResultProcessor.extract_value(result, action.returns, [], template, …)`. No
  `fields`, or `[]`, keeps the old bare path. `fields` stays optional for these
  actions.

**Extraction (`ResultProcessor.extract_custom_type_value/3`)**, reached from
`extract_value`'s default branch when the template is non-empty and the type is
declared:

- the value is read as a map (structs included), a keyword list as a map, a
  tuple by the declared fields' positions; anything else falls back to
  `normalize_primitive/1`;
- each selected field is keyed by its client name
  (`CustomTypeFields.client_name/2`, output formatter); undeclared keys are
  dropped;
- untyped sub-fields (unconstrained `:map`, `:term`, arrays of them, and
  named types whose definition is one of those) are kept as produced; the others go through `normalize_primitive/1`, so decimals,
  dates and atoms reach the wire as strings, as 0.20 sends them;
- the result is wrapped in `%AshTypescript.Rpc.SelectedFields{values: …}`
  (`lib/ash_typescript/rpc/selected_fields.ex`);
- in an array of a declared type selected by sub-field, items that were `nil`
  stay `nil`, as 0.20 keeps them (`extract_array_value/4`); every other array,
  bare ones of declared types included, still drops `nil` items (0.19.3).

A declared type inside a tuple is reached through the tuple's typed-map
extraction, which reads element positions from the type, not the template
(nested entries, `{field, nested_template}`, carry no index), as 0.20 does.
This also fixed nested typed maps inside tuples, which came back `nil`.

**Why `SelectedFields` exists:** `ValueFormatter`'s branch for map-storage
custom types formats every key of a bare value, and can't tell a bare value
from a nested one by its type. A nested value must not be formatted again: its
keys are already client names (an explicit `"accentColor"` would become
`"AccentColor"` under `:pascal_case`), and untyped sub-field values must pass
unchanged. So `ValueFormatter.format/7` has a clause for `%SelectedFields{}`,
ahead of the `%Ash.Info.Manifest.Type{}` dispatch, that returns `values` as
they are. A `Jason.Encoder` on the struct (encoding `values`) is a safety net;
the sub-field selection tests assert that no struct is left in any position.

### Key Processing Steps

1. **Atomization**: Convert map keys to atoms, apply `field_names` mappings
2. **Classification**: Determine field kind from the manifest type (`kind` dispatch)
3. **Validation**: Verify fields exist and are accessible
4. **Load/Select Separation**: Generate proper Ash query parameters
5. **Template Building**: Create extraction template for efficient result filtering

## Error Handling

The `ErrorBuilder` module provides comprehensive error responses for all failure modes:

- Field validation errors with exact paths
- Missing required parameters
- Unknown fields with suggestions
- Calculation argument errors
- Ash framework errors
- Type mismatches

Each error includes:
- Clear error type
- Human-readable message
- Field path (when applicable)
- Helpful suggestions

**Note (0.18)**: the client-facing error JSON is unchanged, but the *internal* error
tuples thrown by field processing now carry `%Ash.Info.Manifest.Type{}` values where
they previously carried raw Ash types. Elixir code pattern-matching on those tuples
(e.g. `{:invalid_field_selection, :primitive_type, type, fields, path}`) sees new shapes.

## Performance Optimizations

1. **Single-pass validation** - Fail fast on first error
2. **Pre-computed extraction templates** - No runtime field parsing
3. **Efficient result filtering** - Direct field extraction
4. **Minimal data copying** - In-place transformations where possible

## Usage Examples

### Basic RPC Call

```elixir
# In your Phoenix controller or LiveView
# NOTE: run_action/3 returns a formatted map (@spec ... :: map()), never an
# {:ok, _} / {:error, _} tuple. Match on the "success" key.
def handle_event("fetch_todos", params, socket) do
  case AshTypescript.Rpc.run_action(:my_app, socket, params) do
    %{"success" => true, "data" => data} ->
      {:noreply, assign(socket, todos: data)}

    %{"success" => false, "errors" => errors} ->
      {:noreply, put_flash(socket, :error, inspect(errors))}
  end
end
```

### Direct Pipeline Usage (Advanced)

```elixir
# For custom processing needs
with {:ok, request} <- Pipeline.parse_request(:my_app, conn, params),
     {:ok, result} <- Pipeline.execute_ash_action(request),
     {:ok, filtered} <- Pipeline.process_result(result, request) do
  # Pass the request to format_output/2 for type-aware formatting.
  # format_output/1 exists but is the non-type-aware variant (used only for
  # error envelopes, which carry no resource types).
  formatted = Pipeline.format_output(%{success: true, data: filtered}, request)
  json(conn, formatted)
end
```

## Configuration

### RPC Action Options

#### `enable_filter?` Option

Controls whether client-side filtering is enabled for a read action. Defaults to `true`.

```elixir
rpc_action :list_todos, :read                        # Filter enabled (default)
rpc_action :list_todos_no_filter, :read, enable_filter?: false  # Filter disabled
```

**When `enable_filter?: false`**:
- **Codegen**: `supports_filtering` is set to `false` in action context
- **TypeScript**: No `filter` field in generated config type
- **Pipeline**: Filter dropped in Stage 1 (parse_request) - client filter ignored
- **Sorting**: Still available (`supports_sorting` is independent)

#### `enable_sort?` Option

Controls whether client-side sorting is enabled for a read action. Defaults to `true`.

```elixir
rpc_action :list_todos, :read                        # Sort enabled (default)
rpc_action :list_todos_no_sort, :read, enable_sort?: false  # Sort disabled
rpc_action :list_todos_minimal, :read, enable_filter?: false, enable_sort?: false  # Both disabled
```

**When `enable_sort?: false`**:
- **Codegen**: `supports_sorting` is set to `false` in action context
- **TypeScript**: No `sort` field in generated config type
- **Pipeline**: Sort dropped in Stage 1 (parse_request) - client sort ignored
- **Filtering**: Still available (`supports_filtering` is independent)

**Implementation locations for both options**:
- DSL schema: `lib/ash_typescript/rpc.ex` (RpcAction struct + schema)
- Action context: `lib/ash_typescript/rpc/codegen/helpers/config_builder.ex:60-81`
- Config generation: `lib/ash_typescript/rpc/codegen/function_generators/function_core.ex:175-181`
- Pipeline drop: `lib/ash_typescript/rpc/pipeline.ex:181-185` — the flags are read at
  runtime from the entrypoint decoration via `Custom.filtering_enabled?/1` and
  `Custom.sorting_enabled?/1`, not from the `RpcAction` struct

#### `allowed_loads` Option

Restricts loadable fields to only those specified (whitelist approach). Accepts atoms for simple fields or keyword lists for nested fields.

```elixir
rpc_action :list_todos, :read                                    # All loads allowed (default)
rpc_action :list_todos_user_only, :read, allowed_loads: [:user]  # Only user relationship
rpc_action :list_todos_nested, :read, allowed_loads: [:user, comments: [:author]]  # Nested
```

**When `allowed_loads` is set**:
- **Validation**: Only specified fields can be loaded
- **Nested syntax**: `[parent: [:child]]` allows parent but restricts child loading
- **Pipeline**: Validation in Stage 1 (parse_request) - rejected loads return `{:error, {:load_not_allowed, fields}}`
- **TypeScript**: A restricted `<Action>Schema` (an `Omit<...>` over the base resource
  schema, plus a rewritten `__primitiveFields`) is generated by
  `codegen/type_generators/restricted_schema.ex`, so disallowed loads are rejected
  at compile time as well as at runtime

#### `denied_loads` Option

Denies loading of the specified fields (blacklist approach). Accepts atoms for simple fields or keyword lists for nested fields.

```elixir
rpc_action :list_todos, :read                                   # All loads allowed (default)
rpc_action :list_todos_no_user, :read, denied_loads: [:user]    # Deny user relationship
rpc_action :list_todos_no_nested, :read, denied_loads: [comments: [:todo]]  # Deny nested
```

**When `denied_loads` is set**:
- **Validation**: Specified fields cannot be loaded
- **Nested syntax**: `[parent: [:child]]` denies child on parent (parent itself allowed)
- **Pipeline**: Validation in Stage 1 (parse_request) - denied loads return `{:error, {:load_denied, fields}}`
- **TypeScript**: A restricted `<Action>Schema` (an `Omit<...>` over the base resource
  schema, plus a rewritten `__primitiveFields`) is generated by
  `codegen/type_generators/restricted_schema.ex`, so denied loads are rejected at
  compile time as well as at runtime

**Enforcement point (0.18)**: restrictions are checked *during* field selection,
not afterwards. `Pipeline.parse_request/4` normalizes the spec once with
`LoadRestrictions.normalize/1` and passes it via the `:load_restrictions` opt
into the ctx; `FieldSelector.check_load_allowed!/3` then calls
`LoadRestrictions.check!/2` with `path ++ [internal_name]` at **every** site
where the walk appends to the load statement (simple calc/aggregate, nested
relationship, nested calc, complex calc, calc with args, relationship query
envelope, embedded/union attribute carrying nested loads). A load therefore
cannot reach the load statement without being checked, and there is no second
traversal that could disagree about what is being loaded.

Before 0.18 the check ran on the finished Ash load statement and reverse-engineered
paths from it. That was lossy in two ways: nested bare atoms were dropped
wholesale (so a nested scalar load — a no-arg calculation or aggregate on a
related resource — escaped both options), and envelope loads were spread by Ash
across `query.load`, `query.calculations`, `query.aggregates` and
`query.load_through[:attribute]`, of which only the first was read.

`check!/2` throws `{:load_not_allowed, [path]}` / `{:load_denied, [path]}`, which
`FieldSelector.process/5`'s existing `catch` surfaces as `{:error, tuple}` and
`ErrorBuilder` already formats — so the error contract is unchanged, except that
it now reports the first offending path (fail-fast, like every other
field-processing error) rather than the full list.

**Restricted schema shape (0.18)**: every restricted schema is emitted by
`build_restricted_schema/5` as

```ts
type XSchema = Omit<Base, '__primitiveFields' | 'a' | 'b'> & {
  __primitiveFields: Exclude<Base["__primitiveFields"], 'a' | 'b'>;
  // relationship / embedded / union overrides, when any
};
```

When the resource schema has a `__customTypeFields` marker
(`ResourceSchemas.custom_type_fields_marker?/1`), `'__customTypeFields'` is
omitted too and rewritten as `Omit<Base["__customTypeFields"], 'a' | 'b'>`, so a
denied custom-type field can't be selected by sub-field either.

Rewriting `__primitiveFields` is what makes scalar loads (calculations,
aggregates) restrictable: `LeafFieldSelection<T> = T["__primitiveFields"]`, a
string-literal union `Omit` cannot reach, so before 0.18 omitting a scalar load
had no effect on field selection. Omit keys are built with the resource-aware
`format_client_field_name/2` — with `format_output_field/1` a mapped name
(`field_names is_active?: "isActive"`) emitted `'isActive?'` and the `Omit`
silently did nothing. A flat `allowed_loads` entry is omitted only when an
override replaces it (relationships/embedded/unions get an `AttributesOnlySchema`
override); scalar allows have no override, so omitting them would forbid the very
field the action allows.

**Mutual Exclusivity**: `allowed_loads` and `denied_loads` cannot be used together on the same rpc_action. The verifier will raise a compile-time error.

**Key Differences**:
| Aspect | `allowed_loads` | `denied_loads` |
|--------|-----------------|----------------|
| **Approach** | Whitelist | Blacklist |
| **Default** | Nothing loadable | Everything loadable |
| **Use case** | Lean endpoint with a small, explicit loadable surface | Block a few expensive loads while allowing most |

Load restrictions shape an action's API surface (typically to keep expensive
loads off endpoints that don't need them) — they are **not** an authorization
mechanism. Ash policies apply to every load regardless of these options.

**Implementation locations**:
- DSL schema: `lib/ash_typescript/rpc.ex` (RpcAction struct + schema)
- Decoration: `lib/ash_typescript/manifest/decorator.ex` (`load_restrictions/1`), read at
  runtime via `AshTypescript.Manifest.Custom.load_restrictions/1`
- Load validation: `lib/ash_typescript/rpc/load_restrictions.ex` (`normalize/1`,
  `check!/2`), called from `field_selector.ex` (`check_load_allowed!/3`) at each
  load-append site. `pipeline.ex` only normalizes the spec and passes it into
  field processing as the `:load_restrictions` opt.
- Codegen: `lib/ash_typescript/rpc/codegen/type_generators/restricted_schema.ex`
- Verifier: `lib/ash_typescript/manifest/verifiers/verify_rpc.ex` (runs at manifest-module
  compile time — the old `lib/ash_typescript/rpc/verify_rpc.ex` no longer exists)
- Tests: `test/ash_typescript/rpc/load_restrictions_test.exs`

### Field Formatters

Configure input/output field formatting in your config:

```elixir
config :ash_typescript,
  input_field_formatter: :camel_case,  # From client
  output_field_formatter: :camel_case  # To client
```

**Note**: Unconstrained map inputs and outputs bypass these formatters entirely.

### Multitenancy

Configure tenant parameter handling:

```elixir
config :ash_typescript,
  require_tenant_parameters: false  # Get from connection instead
```

## Unconstrained Map Processing

**Critical**: Actions with unconstrained map inputs or outputs have special pipeline behavior that bypasses standard field processing.

### Pipeline Stage Behavior

#### Stage 1: Parse Request (Unconstrained Maps)
- **Input maps**: Skip input field formatting - pass field names as-is
- **Field validation**: Skip standard field validation for unconstrained inputs
- **Template building**: No extraction template created for unconstrained outputs

#### Stage 2: Execute Ash Action (Unconstrained Maps)
- **Input processing**: Unconstrained map inputs passed directly to action without formatting
- **Query building**: No select/load statements applied for unconstrained outputs

#### Stage 3: Process Result (Unconstrained Maps)
- **Result extraction**: Skip field selection processing for unconstrained outputs
- **Template application**: No extraction template applied - entire result passed through

#### Stage 4: Format Output (Unconstrained Maps)
- **Field formatting**: Skip output field formatter for unconstrained maps
- **Structure preservation**: Return original field names and structure as-is

### Identification of Unconstrained Maps

Detection reads from the manifest action (`%Ash.Info.Manifest.Action{}`), never
`Ash.Resource.Info` — see the "Action shape contract" in AGENTS.md.

```elixir
# Input: an input entry is an unconstrained map when its resolved type is :map
# with empty/nil constraints. Inputs come from action.inputs (unified args +
# accepted attributes), each carrying a resolved %Ash.Info.Manifest.Type{}.
def unconstrained_map_input?(action, arg_name) do
  case Enum.find(action.inputs, &(&1.name == arg_name)) do
    %{type: %Ash.Info.Manifest.Type{kind: :map, constraints: c}} when c == [] or c == nil -> true
    _ -> false
  end
end

# Output: classify the action's resolved returns type via ActionIntrospection.
def unconstrained_map_output?(action) do
  case ActionIntrospection.action_returns_field_selectable_type?(action) do
    {:ok, type, _} when type in [:unconstrained_map, :array_of_unconstrained_map] -> true
    _ -> false
  end
end
```

### Performance Implications
- **Faster processing**: Skips field validation and extraction phases
- **Lower memory usage**: No template building or field transformation
- **Direct passthrough**: Minimal data manipulation

### Testing Pipeline with Unconstrained Maps

```elixir
# Test unconstrained input processing
mcp__tidewave__project_eval("""
params = %{
  "resource" => "DataProcessor",
  "action" => "process_raw_data",
  "input" => %{
    "raw_data" => %{
      "user_name" => "john",  # No camelCase conversion
      "created_at" => "2024-01-01",
      "nested_data" => %{"field_one" => "value"}
    }
  }
}

AshTypescript.Rpc.Pipeline.parse_request(:my_app, %{}, params)
""")
```

## Performance Patterns

- **Pre-computation**: Build extraction templates during parsing, not during result processing
- **Context passing**: Use context structs to avoid parameter threading
- **Field validation**: Validate early to fail fast

## Common Issues

### Field Processing Issues
- **Unknown field errors**: Field not found in resource or not accessible
- **Dual-nature conflicts**: Embedded resources incorrectly classified as simple attributes
- **Template mismatches**: Extraction template doesn't match actual query results

### Pipeline Issues
- **Stage failures**: Check error messages for specific stage that failed
- **Performance issues**: Profile specific stages, not entire system
- **Configuration issues**: Verify field formatters and tenant settings

## Debugging

Use Tidewave for step-by-step field processing debugging:

```elixir
mcp__tidewave__project_eval("""
fields = ["id", %{"user" => ["name"]}]
AshTypescript.Rpc.RequestedFieldsProcessor.process(
  AshTypescript.Test.Todo, :read, fields
)
# => {:ok, {[:id], [user: [:name]], [:id, {:user, [:name]}]}}
""")
```

`process/4` takes an optional 4th argument, the **manifest module** — it defaults to
`AshTypescript.manifest_module()`. Pass an inline manifest module when debugging a
scoped/test manifest.


## ValueFormatter: Unified Value Formatting

The `ValueFormatter` module (`lib/ash_typescript/rpc/value_formatter.ex`) provides unified type-aware formatting for both input and output data. It is the core engine that handles recursive field name conversion throughout nested data structures.

### Design Principles

**Key Insight**: Every composite value is modeled as a value plus its resolved
`%Ash.Info.Manifest.Type{}`. The type itself provides all context needed for
formatting - no external "resource" parameter is required because each type is
self-describing. All type dispatch goes through manifest structs; raw Ash type
atoms and `{:array, _}` tuples are resolved via `TypeResolver.resolve/2` in
fallback clauses.

| When `type` is... | Field types come from... | Field mappings come from... |
|-------------------|--------------------------|----------------------------|
| Ash Resource | `Ash.Info.Manifest.get_field_or_relationship/3` | `Custom.original_field_name/2` (input) / `FieldFormatter.format_field_for_client/3` → `Custom.formatted_field_name/3` (output) |
| NewType/TypedStruct | `Type.find_field_type/2` | `Custom.type_field_name_mappings_pair/1`, falling back to `Helpers.typescript_field_names/1` |
| `kind: :map` / `:struct` with fields | `Type.get_fields/1` + `Type.find_field_type/2` | Formatter only (no explicit mappings) |
| `kind: :union` | `type_info.members` | Member-specific |

### API

```elixir
@spec format(value, type, constraints, formatter, direction, resource_lookups, type_index) ::
        formatted_value
      when direction: :input | :output

# `type`        - %Ash.Info.Manifest.Type{} | %...Field{} | %...Relationship{} | nil
# `constraints` - UNUSED (kept for backward compatibility at call sites; pass [])
# `resource_lookups` - the manifest resource lookup map (defaults to nil)
# `type_index`  - reserved (defaults to %{})

# Example usage — arity 5 still works via the defaults, and a bare resource
# module resolves through the raw-atom fallback clause:
ValueFormatter.format(
  %{user_id: "123", color_palette: %{primary: "#fff"}},
  MyApp.Todo,
  [],
  :camel_case,
  :output
)
# => %{"userId" => "123", "colorPalette" => %{"primary" => "#fff"}}
```

### Type Categories Handled

| Category | Detection | Processing |
|----------|-----------|------------|
| **Named type reference** | `kind: :type_ref` | Resolves via `AshTypescript.type_lookup/0`, re-dispatches |
| **Ash Resource / embedded** | `kind in [:resource, :embedded_resource]` | Formats each field using the manifest resource, respects `field_names` DSL |
| **Struct/Map wrapping a resource** | `kind in [:struct, :map]` and `Type.effective_module/1` is an Ash resource | Same as Ash Resource |
| **TypedStruct/NewType** | `Helpers.has_typescript_field_names?/1` | Uses decoration (or the `typescript_field_names/0` callback) for field mappings |
| **Map/Struct with fields** | `kind in [:struct, :map]` and `Type.has_fields?/1` | Formats using `Type.get_fields/1` |
| **Tuple / Keyword** | `kind in [:tuple, :keyword]` | Formats using field specs |
| **Union** | `kind: :union` | Identifies member from `type_info.members`, formats recursively |
| **Custom type selected by sub-field** | value is `%AshTypescript.Rpc.SelectedFields{}` | Returns its `values` (keyed and converted by `ResultProcessor`) |
| **Custom type with map storage** | `Ash.Type.storage_type(module) == :map` | Stringifies all keys (bare selection) |
| **Arrays** | `kind: :array` | Formats each element with `item_type` |
| **Relationships** | `%Ash.Info.Manifest.Relationship{}` | `cardinality: :many` maps the list; `:one` formats a single record |

### How It Integrates

```
┌─────────────────────────────────────────────────────────────────┐
│                        RPC Pipeline                             │
├─────────────────────────────────────────────────────────────────┤
│  Stage 1: Parse Request                                         │
│     └─> InputFormatter.format/6                                 │
│            └─> ValueFormatter.format(value, type, [], formatter,│
│                                      :input, resource_lookups)  │
├─────────────────────────────────────────────────────────────────┤
│  Stage 4: Format Output                                         │
│     └─> OutputFormatter.format/6                                │
│            └─> ValueFormatter.format(value, type, [], formatter,│
│                                      :output, resource_lookups) │
└─────────────────────────────────────────────────────────────────┘
```

`InputFormatter.format/6` and `OutputFormatter.format/6` each take 4 required args
plus 2 defaults (`resource_lookups`, `type_index`), so `/4` remains callable.

### Recursive Type Resolution

When processing nested values, `ValueFormatter` automatically determines the correct
type context. For a resource it looks each key up in the manifest:

```elixir
# In format_resource/5:
field_or_rel =
  Ash.Info.Manifest.get_field_or_relationship(resource_lookups, resource, internal_key)

# The result is passed straight back into format/7, which has dedicated clauses for
# %Ash.Info.Manifest.Field{} (unwraps :type) and %Ash.Info.Manifest.Relationship{}.
# Relationship cardinality is handled by clause matching, not by synthesizing a type:
# - cardinality: :many -> Enum.map over the list, formatting each as `destination`
# - otherwise         -> format a single record as `destination`
```

### Example: Deep Nesting

```elixir
# Input data with nested structures
input = %{
  "userId" => "123",
  "metadata" => %{                    # Embedded resource
    "createdBy" => "admin",
    "tags" => ["urgent"],
    "stats" => %{                     # TypedStruct with field mappings
      "totalCount1" => 5              # Maps to :total_count_1
    }
  },
  "content" => %{                     # Union type
    "text" => %{                      # Union member
      "body" => "Hello"
    }
  }
}

# ValueFormatter traverses each level:
# 1. Top-level: Todo resource -> formats userId, metadata, content
# 2. metadata: TodoMetadata embedded resource -> formats fields
# 3. stats: TaskStats TypedStruct -> uses typescript_field_names/0
# 4. content: Union -> identifies member, formats recursively
```

## Key Files

- `lib/ash_typescript/rpc/pipeline.ex` - Four-stage orchestration
- `lib/ash_typescript/rpc/requested_fields_processor.ex` - Field processing entry point (delegator)
- `lib/ash_typescript/rpc/field_processing/` - Type-driven field processing:
  - `atomizer.ex` - Client→internal field name conversion
  - `field_selector.ex` - **Unified type-driven field selection** (mirrors `ValueFormatter` pattern)
  - `field_selector/validation.ex` - Field validation helpers
- `lib/ash_typescript/rpc/result_processor.ex` - Template-based result extraction
- `lib/ash_typescript/rpc/selected_fields.ex` - Wrapper for a custom type's extracted sub-fields (see "Custom Types With Declared Fields")
- `lib/ash_typescript/type_system/custom_type_fields.ex` - Declared fields of map-like custom types
- `lib/ash_typescript/rpc/value_formatter.ex` - **Unified type-aware value formatting**
- `lib/ash_typescript/rpc/input_formatter.ex` - Input formatting (delegates to ValueFormatter)
- `lib/ash_typescript/rpc/output_formatter.ex` - Output formatting (delegates to ValueFormatter)
- `lib/ash_typescript/rpc/request.ex` - Request data structure
- `lib/ash_typescript/rpc/error_builder.ex` - Comprehensive error handling

## Testing

The pipeline is extensively tested in:
- `test/ash_typescript/rpc/` - RPC-specific tests
- Each pipeline stage has dedicated test coverage
- Field processing edge cases are thoroughly tested
