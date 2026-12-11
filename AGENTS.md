<!--
SPDX-FileCopyrightText: 2025 Torkild G. Kjevik
SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs.contributors>

SPDX-License-Identifier: MIT
-->

# AshTypescript - AI Assistant Guide

## Project Overview

**AshTypescript** generates TypeScript types and RPC clients from Ash resources, providing end-to-end type safety between Elixir backends and TypeScript frontends.

**Key Features**: Type generation, RPC client generation, Phoenix channel RPC actions, typed channel event subscriptions, typed controller route helpers, action metadata support, nested calculations, multitenancy, embedded resources, union types, field/argument/metadata name mapping, load restrictions, configurable RPC warnings, JSON manifest for third-party integrations

## 🚨 Critical Development Rules

### Rule 1: Always Use Test Environment
| ❌ Wrong | ✅ Correct | Purpose |
|----------|------------|---------|
| `mix ash_typescript.codegen` | `mix test.codegen` | Generate types |
| One-off shell debugging | Write proper tests | Debug issues |

**Why**: Test resources (`AshTypescript.Test.*`) and the test manifest module only compile/configure in `:test`. Running codegen in dev raises ``No `:manifest` module configured``.

### Rule 2: Documentation-First Workflow
For any complex task (3+ steps):
1. **Check documentation index below** to find relevant documentation
2. **Read recommended docs first** to understand patterns
3. **Then implement** following established patterns

**Skip documentation → broken implementations, wasted time**

## Essential Workflows

### Type Generation Workflow
```bash
mix test.codegen                      # Generate TypeScript types
cd test/ts && npm run compileGenerated # Validate compilation
mix test                              # Run Elixir tests
```

### Domain Configuration
```elixir
defmodule MyApp.Domain do
  use Ash.Domain, extensions: [AshTypescript.Rpc]

  typescript_rpc do
    resource MyApp.Todo do
      rpc_action :list_todos, :read
      rpc_action :list_todos_no_filter, :read, enable_filter?: false  # Disable client filtering
      rpc_action :list_todos_no_sort, :read, enable_sort?: false      # Disable client sorting
      # Load restrictions - control which relationships/calculations clients can load
      rpc_action :list_todos_limited, :read, allowed_loads: [:user]           # Whitelist
      rpc_action :list_todos_no_user, :read, denied_loads: [:user]            # Blacklist
      rpc_action :list_todos_nested, :read, allowed_loads: [comments: [:author]]  # Nested
    end
  end
end
```

### Manifest Module (Required)

Every AshTypescript project **must** declare a manifest module and register it in config. `mix test.codegen`/`mix ash_typescript.codegen` and the runtime RPC pipeline both read all action/resource/type shape from this manifest (a decorated `Ash.Info.Manifest`). Codegen raises if `:manifest` is unset.

```elixir
# config/config.exs (config/test.exs for this repo's test suite)
config :ash_typescript, manifest: MyApp.AshTypescriptManifest

# lib/my_app/ash_typescript_manifest.ex
defmodule MyApp.AshTypescriptManifest do
  use AshTypescript.Manifest, otp_app: :my_app
end
```

The module walks `Ash.Info.domains(otp_app)` by default. For scoped/inline manifests (e.g. building from a freshly-defined domain in a test) pass `domains: [MyTest.InlineDomain]`. `handle_opts/1` injects static compile-time dependencies on the configured domains, so editing a resource recompiles the manifest — incremental `mix test.codegen` is never stale. Access precomputed lookups via `AshTypescript.action_lookup/0`, `resource_lookup/0`, `type_lookup/0`, `rpc_action_lookup/0`, `typed_query_lookup/0`; ash_typescript-owned decoration lives under `custom.ash_typescript` and is read through `AshTypescript.Manifest.Custom`.

### Typed Controller Configuration

Three syntaxes are supported for defining routes:

```elixir
defmodule MyApp.Session do
  use AshTypescript.TypedController

  typed_controller do
    module_name MyAppWeb.SessionController

    # Verb shortcut (preferred) — method is the entity name
    get :auth do
      run fn conn, _params -> render_inertia(conn, "Auth") end
    end

    # Positional method arg
    route :login, :post do
      run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "OK") end
      argument :code, :string, allow_nil?: false
      # Optional: rename the generated schemas to dodge RPC action collisions
      zod_schema_name "loginRouteZodSchema"
      valibot_schema_name "loginRouteValibotSchema"
    end

    # Declared JSON response → `{Route}Result` TS type + typed fetch function (GET too).
    # Plain data only (no resources/unions); `json/2` formats per output_field_formatter
    get :current_user do
      returns :map
      constraints fields: [user_id: [type: :uuid, allow_nil?: false]]
      run fn conn, _params -> AshTypescript.TypedController.json(conn, %{user_id: "..."}) end
    end

    # Method defaults to :get when omitted. Arguments accept any Ash type form,
    # arrays included; GET args become query params (`?tags[]=a&tags[]=b`)
    route :home do
      run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "Home") end
      argument :tags, {:array, :string}, constraints: [items: [min_length: 2]]
    end
  end
end
```

### TypeScript Usage
```typescript
import { listTodos, buildCSRFHeaders } from './ash_rpc';

const todos = await listTodos({
  fields: ["id", "title", { user: ["name"] }],
  headers: buildCSRFHeaders()
});
```

### Phoenix Channel-based RPC Actions

**Generated Channel Functions**: AshTypescript generates channel functions with `Channel` suffix:
```typescript
import { Channel } from "phoenix";
import { listTodos, listTodosChannel } from './ash_rpc';

// HTTP-based (always available)
const httpResult = await listTodos({
  fields: ["id", "title"],
  headers: buildCSRFHeaders()
});

// Channel-based (when enabled)
listTodosChannel({
  channel: myChannel,
  fields: ["id", "title"],
  resultHandler: (result) => {
    if (result.success) {
      console.log("Todos:", result.data);
    } else {
      console.error("Error:", result.errors);
    }
  },
  errorHandler: (error) => console.error("Channel error:", error),
  timeoutHandler: () => console.error("Timeout")
});
```

### Typed Channel Event Subscriptions

For typed one-way push events from Ash PubSub publications.

**Recommended**: Use `transform :some_calc` to reference a resource calculation.
Ash auto-derives the `returns` type when the calculation uses `:auto`, so
AshTypescript gets the type information it needs without manual `returns` declarations.

```elixir
# Resource with calculation transforms (recommended)
defmodule MyApp.Post do
  use Ash.Resource, notifiers: [Ash.Notifier.PubSub]

  pub_sub do
    module MyApp.Endpoint
    prefix "posts"

    publish :create, [:id], event: "post_created", public?: true, transform: :post_summary
    publish :update, [:id], event: "post_updated", public?: true, transform: :post_summary
  end

  calculations do
    calculate :post_summary, :auto, expr(%{id: id, title: title}) do
      public? true
    end
  end
  # ...
end

# Channel definition — must also be a Phoenix channel (compile warning otherwise).
# Declared events are auto-intercepted and payloads formatted with the
# output_field_formatter before push, so the wire matches the generated types.
defmodule MyAppWeb.OrgChannel do
  use Phoenix.Channel
  use AshTypescript.TypedChannel

  typed_channel do
    topic "org:*"

    resource MyApp.Post do
      publish :post_created
      publish :post_updated
    end
  end

  @impl true
  def join("org:" <> _org_id, _payload, socket), do: {:ok, socket}
end
```

You can also use explicit `returns` with an anonymous function transform, but
this requires manually keeping the type and transform in sync:

```elixir
publish :create, [:id],
  event: "post_created",
  public?: true,
  returns: :map,
  constraints: [fields: [id: [type: :uuid], title: [type: :string]]],
  transform: fn notification -> %{id: notification.data.id, title: notification.data.title} end
```

```typescript
import { createOrgChannel, onOrgChannelMessages, unsubscribeOrgChannel } from './ash_typed_channels';

const channel = createOrgChannel(socket, orgId);
const refs = onOrgChannelMessages(channel, {
  post_created: (payload) => console.log("New post:", payload),
  post_updated: (payload) => console.log("Updated:", payload),
});
// Cleanup: unsubscribeOrgChannel(channel, refs);
```

## Runtime Introspection (Tidewave MCP)

**Use these tools instead of shell commands for Elixir evaluation:**

| Tool | Purpose |
|------|---------|
| `mcp__tidewave__project_eval` | **Primary tool** - evaluate Elixir in project context |
| `mcp__tidewave__get_docs` | Get module/function documentation |
| `mcp__tidewave__get_source_location` | Find source locations |

**Debug Examples:**
```elixir
# Debug field processing
mcp__tidewave__project_eval("""
fields = [:id, :title, %{user: [:name]}]
AshTypescript.Rpc.RequestedFieldsProcessor.process(
  AshTypescript.Test.Todo, :read, fields
)
""")
```

## Codebase Navigation

### Key File Locations

| Purpose | Location |
|---------|----------|
| **Core type generation (entry point)** | `lib/ash_typescript/codegen.ex` (delegator) |
| **Type system introspection** | `lib/ash_typescript/type_system/introspection.ex` |
| **Declared fields of map-like custom types (sub-field selection, 0.19.4)** | `lib/ash_typescript/type_system/custom_type_fields.ex` (`CustomTypeFields.fields/1`, read by runtime, codegen and the verifier) |
| **RPC resource discovery & warnings** | `lib/ash_typescript/codegen/type_discovery.ex` |
| **Reachability analysis** | `Ash.Info.Manifest.Generator.Reachability` (ash core) |
| **Manifest module (Spark DSL, required per-app)** | `lib/ash_typescript/manifest.ex` |
| **Manifest Custom decoration accessors** | `lib/ash_typescript/manifest/custom.ex` |
| **Manifest decorator & transformers** | `lib/ash_typescript/manifest/decorator.ex`, `lib/ash_typescript/manifest/transformers/` |
| **Manifest verifiers (RPC-extension scope)** | `lib/ash_typescript/manifest/verifiers/` |
| **Custom type field declarations verifier** | `lib/ash_typescript/manifest/verifiers/verify_custom_type_fields.ex` (`VerifyCustomTypeFields`) |
| **Action introspection helper** | `lib/ash_typescript/rpc/codegen/helpers/action_introspection.ex` |
| **Type aliases generation** | `lib/ash_typescript/codegen/type_aliases.ex` |
| **TypeScript type mapping** | `lib/ash_typescript/codegen/type_mapper.ex` |
| **Resource schema generation** | `lib/ash_typescript/codegen/resource_schemas.ex` |
| **Filter types generation** | `lib/ash_typescript/codegen/filter_types.ex` |
| **Sort types generation** | `lib/ash_typescript/codegen/sort_types.ex` |
| **Zod schema generation** | `lib/ash_typescript/codegen/zod_schema_generator.ex` |
| **Valibot schema generation** | `lib/ash_typescript/codegen/valibot_schema_generator.ex` |
| **Utility types generation** | `lib/ash_typescript/codegen/utility_types.ex` |
| **Import path resolution** | `lib/ash_typescript/codegen/import_resolver.ex` |
| **Shared types generator** | `lib/ash_typescript/codegen/shared_types_generator.ex` |
| **Shared schema generator** | `lib/ash_typescript/codegen/shared_schema_generator.ex` |
| **Schema formatter behaviour** | `lib/ash_typescript/codegen/schema_formatter.ex` |
| **Schema core (shared logic)** | `lib/ash_typescript/codegen/schema_core.ex` |
| **Multi-file orchestrator** | `lib/ash_typescript/codegen/orchestrator.ex` |
| **RPC client generation** | `lib/ash_typescript/rpc/codegen.ex` |
| **TypeScript static code (RPC)** | `lib/ash_typescript/rpc/codegen/typescript_static.ex` |
| **JSDoc comment generation** | `lib/ash_typescript/rpc/codegen/function_generators/jsdoc_generator.ex` |
| **Manifest generation (Markdown)** | `lib/ash_typescript/rpc/codegen/manifest_generator.ex` |
| **Manifest generation (JSON)** | `lib/ash_typescript/rpc/codegen/json_manifest_generator.ex` |
| **Namespace resolution** | `lib/ash_typescript/rpc/codegen/rpc_config_collector.ex` |
| **Pipeline orchestration** | `lib/ash_typescript/rpc/pipeline.ex` |
| **Field processing (entry point)** | `lib/ash_typescript/rpc/requested_fields_processor.ex` (delegator) |
| **Field atomization** | `lib/ash_typescript/rpc/field_processing/atomizer.ex` |
| **Field selection (type-driven)** | `lib/ash_typescript/rpc/field_processing/field_selector.ex` |
| **Field validation helpers** | `lib/ash_typescript/rpc/field_processing/field_selector/validation.ex` |
| **Load restriction enforcement** | `lib/ash_typescript/rpc/load_restrictions.ex` (checked from `field_selector.ex`) |
| **Result extraction** | `lib/ash_typescript/rpc/result_processor.ex` |
| **Sub-field selection result wrapper** | `lib/ash_typescript/rpc/selected_fields.ex` (`%SelectedFields{}`, built by `ResultProcessor`, unwrapped by `ValueFormatter`) |
| **Unified field extraction** | `lib/ash_typescript/rpc/field_extractor.ex` |
| **Unified value formatting** | `lib/ash_typescript/rpc/value_formatter.ex` |
| **Input formatting** | `lib/ash_typescript/rpc/input_formatter.ex` (delegates to ValueFormatter) |
| **Output formatting** | `lib/ash_typescript/rpc/output_formatter.ex` (delegates to ValueFormatter) |
| **Resource verifiers (name/type scope)** | `lib/ash_typescript/resource/verifiers/` |
| **Typed controller DSL** | `lib/ash_typescript/typed_controller/dsl.ex` |
| **Typed controller transformers** | `lib/ash_typescript/typed_controller/transformers/` |
| **Typed controller main** | `lib/ash_typescript/typed_controller.ex` |
| **Controller request handler** | `lib/ash_typescript/typed_controller/request_handler.ex` |
| **Controller codegen** | `lib/ash_typescript/typed_controller/codegen.ex` |
| **Controller config discovery** | `lib/ash_typescript/typed_controller/codegen/route_config_collector.ex` |
| **Router introspection** | `lib/ash_typescript/typed_controller/codegen/router_introspector.ex` |
| **Route renderer** | `lib/ash_typescript/typed_controller/codegen/route_renderer.ex` |
| **TypeScript static code (controller)** | `lib/ash_typescript/typed_controller/codegen/typescript_static.ex` |
| **Controller verifier** | `lib/ash_typescript/typed_controller/verifiers/verify_typed_controller.ex` |
| **Typed channel DSL** | `lib/ash_typescript/typed_channel/dsl.ex` |
| **Typed channel main** | `lib/ash_typescript/typed_channel.ex` |
| **Typed channel codegen** | `lib/ash_typescript/typed_channel/codegen.ex` |
| **Typed channel verifier** | `lib/ash_typescript/typed_channel/verifiers/verify_typed_channel.ex` |
| **Channel payload type mapper** | `lib/ash_typescript/codegen/type_mapper.ex` (`map_channel_payload_type/2`) |
| **Test domain** | `test/support/domain.ex` |
| **Primary test resource** | `test/support/resources/todo.ex` |
| **TypeScript validation** | `test/ts/shouldPass/` & `test/ts/shouldFail/` |
| **TypeScript call extractor** | `test/support/ts_action_call_extractor.ex` |
| **Codegen test helper** | `test/support/codegen_test_helper.ex` |
| **Typed controller tests** | `test/ash_typescript/typed_controller/` |
| **Typed channel tests** | `test/ash_typescript/typed_channel/` |
| **Test typed controller** | `test/support/resources/session.ex` |
| **Test router** | `test/support/routes_test_router.ex` |
| **Generated route helpers** | `test/ts/generated_routes.ts` |

## Command Reference

### Core Commands
```bash
mix test.codegen                      # Generate TypeScript (main command)
mix test.codegen --dry-run           # Preview output
mix test                             # Run all tests (do NOT prefix with MIX_ENV=test)
mix test test/ash_typescript/rpc/    # Test RPC functionality
```

### TypeScript Validation (from test/ts/)
```bash
npm run compileGenerated             # Test generated types compile
npm run compileGeneratedRoutes       # Test generated route helpers compile
npm run compileGeneratedTypedChannels # Test generated typed channels compile
npm run compileShouldPass            # Test valid patterns (type-level)
npm run compileShouldFail            # Test invalid patterns fail (type-level)
npm run testZod                      # Run generated Zod schemas against real data
npm run testValibot                  # Run generated Valibot schemas against real data
```

`testZod` / `testValibot` compile and **execute** the generated validation
schemas against fixture inputs — they are the only path that exercises schema
runtime behavior (e.g. catches a bug like an empty `z.object({})` for a type
that should validate `{ amount, currency }`). Always run them after touching
`third_party_types`, constraint generation, or any other validation codegen.

### Quality Checks
```bash
mix format                           # Code formatting
mix credo --strict                   # Linting
```

## Documentation Index

### Core Files

| File | Purpose |
|------|----------|
| [troubleshooting.md](agent-docs/troubleshooting.md) | Development troubleshooting |
| [testing-and-validation.md](agent-docs/testing-and-validation.md) | Test organization and validation procedures |
| [architecture-decisions.md](agent-docs/architecture-decisions.md) | Architecture decisions and context |

### Implementation Documentation Guide

**Consult these when modifying core systems:**

| Working On | See Documentation | Test Files |
|------------|-------------------|------------|
| **Type generation or custom types** | [features/type-system.md](agent-docs/features/type-system.md) | `test/ash_typescript/typescript_codegen_test.exs`; sub-field selection of custom types: `test/ash_typescript/type_system/custom_type_fields_test.exs`, `test/ash_typescript/manifest/verify_custom_type_fields_test.exs`, `test/ash_typescript/rpc/custom_type_{bare_selection,field_selector,subfield_selection}_test.exs`, `test/ash_typescript/codegen/custom_type_subfields_codegen_test.exs`, `test/ts/shouldPass/customTypeSubfields.ts`, `test/ts/shouldFail/customTypeSubfields.ts` |
| **Field/argument name mapping** | [features/field-argument-name-mapping.md](agent-docs/features/field-argument-name-mapping.md) | `test/ash_typescript/rpc/rpc_field_argument_mapping_test.exs` |
| **Action metadata** | [features/action-metadata.md](agent-docs/features/action-metadata.md) | `test/ash_typescript/rpc/rpc_metadata_test.exs`, `test/ash_typescript/rpc/verify_metadata_field_names_test.exs` |
| **RPC pipeline or field processing** | [features/rpc-pipeline.md](agent-docs/features/rpc-pipeline.md) | `test/ash_typescript/rpc/rpc_*_test.exs` |
| **Load restrictions** | [features/rpc-pipeline.md](agent-docs/features/rpc-pipeline.md) (RPC Action Options) | `test/ash_typescript/rpc/load_restrictions_test.exs` |
| **Validation schemas (Zod & Valibot)** | [features/validation-schemas.md](agent-docs/features/validation-schemas.md) | `test/ash_typescript/rpc/zod_constraints_test.exs`, `test/ash_typescript/rpc/valibot_constraints_test.exs`, `test/ash_typescript/rpc/custom_type_schema_test.exs` |
| **Embedded resources** | [features/embedded-resources.md](agent-docs/features/embedded-resources.md) | `test/support/resources/embedded/` |
| **Union types** | [features/union-systems-core.md](agent-docs/features/union-systems-core.md) | `test/ash_typescript/rpc/rpc_run_action_union_*_test.exs`, `test/ash_typescript/union_types_test.exs` |
| **Namespaces, JSDoc, Manifest, JSON Manifest** | [features/developer-experience.md](agent-docs/features/developer-experience.md) | `test/ash_typescript/rpc/namespace_test.exs`, `test/ash_typescript/rpc/json_manifest_generator_test.exs` |
| **Typed controllers & route helpers** | [features/typed-controller.md](agent-docs/features/typed-controller.md) | `test/ash_typescript/typed_controller/` |
| **Typed channel event subscriptions** | [features/typed-channel.md](agent-docs/features/typed-channel.md) | `test/ash_typescript/typed_channel/` |
| **Development patterns** | [development-workflows.md](agent-docs/development-workflows.md) | N/A |

## Key Architecture Concepts

### RPC Pipeline (Four Stages)
1. **parse_request** - Validate input, create extraction templates
2. **execute_ash_action** - Run Ash operations
3. **process_result** - Apply field selection using templates
4. **format_output** - Format for client consumption

**Action shape contract:** the runtime pipeline reads action shape exclusively from `AshTypescript.action_lookup/0` (the cached `Ash.Info.Manifest`) — or `action_lookup/1` when a scoped manifest is threaded through (verifiers, `Manifest.verify_for_domains/1`, `RequestedFieldsProcessor.process/4`). Downstream consumers (`pipeline.ex`, `input_formatter.ex`, `field_selector.ex`) operate on `%Ash.Info.Manifest.Action{}` — `inputs` (unified arguments + accepted attributes), resolved `returns` (`%Ash.Info.Manifest.Type{}`), and pre-folded constraints. Do not reintroduce `Ash.Resource.Info.action/2` in runtime modules; use `ActionIntrospection.get_action!/2` instead.

### Key Modules
- **RequestedFieldsProcessor** (delegator) - Entry point for field processing
- **Field Processing Subsystem** - 3 modules using type-driven dispatch:
  - `Atomizer` - Converts client field names to internal atoms
  - `FieldSelector` - Unified type-driven field selection (mirrors `ValueFormatter` pattern)
  - `FieldSelector.Validation` - Field validation helpers
- **ResultProcessor** - Result extraction using templates
- **Pipeline** - Four-stage orchestration
- **ErrorBuilder** - Comprehensive error handling
- **ValueFormatter** - Unified type-aware value formatting

### Multi-File Codegen Architecture
- **Orchestrator** (`codegen/orchestrator.ex`): Coordinates all file generation — types, Zod, Valibot, RPC, routes, typed channels, namespace re-exports
- **SchemaCore** (`codegen/schema_core.ex`): Shared validation schema logic (topological sort, type mapping, field introspection) used by both Zod and Valibot via `SchemaFormatter` behaviour
- **ImportResolver** (`codegen/import_resolver.ex`): Shared utility for import path resolution and namespace re-export generation (used by both RPC and controller codegen)
- **CodegenTestHelper** (`test/support/codegen_test_helper.ex`): Test wrapper for orchestrator — use `generate_all_content/0` for string assertions, `generate_files/0` for file-level assertions

### Type System Architecture
- **Type Introspection**: Centralized in `type_system/introspection.ex`
- **Codegen Organization**: type_discovery (RPC config & warnings), type_aliases, type_mapper, resource_schemas, filter_types, sort_types; reachability lives in `Ash.Info.Manifest.Generator.Reachability` (ash core)
- **ValueFormatter**: Unified type-aware value formatting with recursive type detection

### Type Inference Architecture
- **Unified Schema**: Single ResourceSchema with `__type` metadata
- **Schema Keys**: Direct classification via key lookup
- **Utility Types**: `UnionToIntersection`, `InferFieldValue`, `InferResult`, `SortString`
- **Sort Types**: Per-resource `{Resource}SortField` union types and `{resource}SortFields` const arrays generated by `sort_types.ex`. RPC functions use `SortString<TodoSortField>` to provide type-safe sort parameters with `+`/`-`/`++`/`--` prefix support.

### Core Patterns
- **Field Selection**: Unified format supporting nested relationships and calculations
- **Embedded Resources**: Full relationship-like architecture with calculation support
- **Union Field Selection**: Selective member fetching with `{ content: ["field1", { nested: ["field2"] }] }`
- **Custom Type Sub-Field Selection (0.19.4)**: a map-like custom type with declared fields (`custom_type_fields` config > `typescript_fields/0` > built-in Money > a NewType's subtype's > `composite_types/1`) is selected bare (0.19.3 output, every key) or by sub-field (`{ price: ["amount"] }`, only declared fields by client name, as 0.20), also as a calculation with arguments (`{ args, fields }`); schemas list such fields in `__customTypeFields`
- **Nested Relationship Query Options**: has_many/many_to_many loads accept an envelope `{ comments: { page, filter, sort, limit, offset, fields } }` — capability-gated in TS, validated at runtime, `page` yields the top-level page shape
- **Union Input Format**: REQUIRED wrapped format `{member_name: value}` for all union inputs
- **Headers Support**: All RPC functions accept optional headers for custom authentication
- **Type-Driven Dispatch**: Both `FieldSelector` and `ValueFormatter` use `{type, constraints}` pattern for recursive processing

## Common Errors

| Error | Cause | Solution |
|-------|-------|----------|
| "No `:manifest` module configured" | `manifest:` config missing | Add `config :ash_typescript, manifest: MyApp.AshTypescriptManifest` and define the module with `use AshTypescript.Manifest, otp_app: :my_app` |
| `UndefinedFunctionError` on `AshTypescript.Test.*` | Test resources not compiled (dev env) | Run via `mix test` / `mix test.codegen`, which set `MIX_ENV=test` via `preferred_envs` |
| "Invalid field names found" | Field/arg with `_1` or `?` | Use `field_names` or `argument_names` DSL options |
| "Invalid field names found in map/keyword/tuple type constraints" | Map constraint fields invalid | Create `Ash.Type.NewType` with `typescript_field_names/0` callback |
| "Unsupported types found — AshTypescript cannot map them" | Reachable type module has no TS mapping | Implement `typescript_type_name/0` on the type, or add `config :ash_typescript, type_mapping_overrides: [{Mod, "<ts type>"}]` |
| "Invalid custom type field declarations found:" (manifest compile, `VerifyCustomTypeFields`) | A malformed `custom_type_fields` entry (checked whether reached or not) or `typescript_fields/0` result of a reached map-like type, two entries for one module, an entry for a module that isn't map-like (`storage_type :map` or composite), Money, or a NewType over one, a field type that isn't an Ash type or isn't scalar, or a sub-field client name that isn't an identifier or that two fields share | Fix the listed entry: `name: [type: …]` with only `constraints`, `allow_nil?`, `description`, `client_name`; a scalar type; or remove the declaration (the type stays bare-only). `custom_type_fields` is checked when the manifest compiles: recompile after changing it to have it checked |
| Warning "Mod is a composite type with non-scalar fields (…), so it stays selectable bare only in 0.19.x" | A reached composite type has a non-scalar `composite_types/1` entry, so it declares no fields | Expected: it stays bare-only until 0.20 |
| `unknown_map_field` or `unknown_field` on a sub-field selection of a custom type | The name isn't a declared field's client name (input-formatter names and bare-value keys don't select). The type is `unknown_field` when a declared field has an explicit client name (`client_name`, `typescript_field_names/0`), as in 0.20 | Use the client name from the generated `__customTypeFields` |
| `field_does_not_support_nesting` on a map-like custom type | The type declares no fields (a NewType over it inherits its subtype's) | Declare its fields: `typescript_fields/0`, a `custom_type_fields` entry, or `composite_types/1` |
| Zod/Valibot schema is `z.any()` for a custom type | Hand-rolled type whose `storage_type/1` has no unambiguous JSON form | Add `zod_mapping_overrides` / `valibot_mapping_overrides`, or express the type as an `Ash.Type.NewType` with constraints |
| Zod/Valibot schema too permissive (e.g. `z.record`) for a custom type | Hand-rolled `:map`-storage type — the shape lives in `cast_input/2` and can't be introspected | Use an `Ash.Type.NewType` with `fields` constraints, or a schema mapping override |
| `Cannot find name 'X'` in generated `ash_zod.ts` / `ash_valibot.ts` | A mapping override references an imported symbol with no matching import | Add `zod_import_into_generated` / `valibot_import_into_generated` (`import_into_generated` does **not** apply to schema files) |
| "Invalid metadata field name" | Metadata field with `_1` or `?` | Use `metadata_field_names` DSL option in `rpc_action` |
| "Metadata field conflicts with resource field" | Metadata field shadows resource field | Rename metadata field or use different mapped name |
| TypeScript `unknown` types | Schema key mismatch | Check `__type` metadata generation |
| Field selection fails | Invalid field format | Use unified field format only |
| "Union input must be a map" | Direct value for union input | Wrap in map: `{member_name: value}` |
| "Union input map contains multiple member keys" | Multiple union members in input | Provide exactly one member key |
| "Union input map does not contain any valid member key" | Invalid or missing member key | Use valid member name from union definition |
| `invalid_query_opts` | Envelope on a non-relationship/to-one field, `args` combined with query opts, or `page` combined with bare `limit`/`offset` | Only use the envelope on has_many/many_to_many; pick `page` or `limit`/`offset` |
| `filter_not_supported` / `sort_not_supported` | Option disabled (`enable_filter?`/`enable_sort?: false`), relationship not `filterable?`/`sortable?`, or top-level param on a non-list read | Check `details.reason`: `disabled` (flag) vs `unsupported` (structural) |
| `pagination_not_supported` | Nested `page` on a relationship whose read action has no pagination, or top-level `page` on a non-paginatable action | Add pagination to the destination read action or use bare `limit`/`offset` |
| Test reads stale generated.ts | Test uses `File.read!("test/ts/generated.ts")` | Use `AshTypescript.Test.CodegenTestHelper.generate_all_content/0` in `setup_all` |
| Controller 422 error | Missing required argument, failed type cast, or a violated argument constraint (min_length/match/min/max — enforced since 0.18) | Check `allow_nil?`, argument types, and declared `constraints`. Note `""` on a nilable string is normalized to `nil`, and strings are trimmed by default |
| "Invalid constraints for argument `x`" | Typed-controller route argument declares constraints the Ash type rejects | Fix the constraint keys/values to match `Ash.Type.constraints/1` for that type |
| Controller 500 error | Handler doesn't return `%Plug.Conn{}` | Return `%Plug.Conn{}` from handler |
| Routes not generated | Missing config | Set `typed_controllers:` (gates generation) and `router:`; `routes_output_file:` auto-derives as `ash_routes.ts` |
| Multi-mount ambiguity | Duplicate mounts without `as:` | Add unique `as:` to each scope |
| "load_not_allowed" error | Requested field not in `allowed_loads` | Add field to `allowed_loads` or remove the option |
| "load_denied" error | Requested field in `denied_loads` | Remove field from `denied_loads` list |
| "allowed_loads contains invalid load paths" | `allowed_loads`/`denied_loads` entry isn't a loadable public field | Fix the path; nested keys validated against the relationship destination |
| "show_metadata contains unknown metadata fields" | `show_metadata` names a field the action's `metadata` doesn't define | Only list declared metadata fields |
| Path param without matching argument | Router path has `:param` but no DSL argument | Add `argument :param, :string` to the route definition |
| Invalid names for TypeScript (controller) | Route/argument names with `_1` or `?`, or that aren't valid identifiers (`:"foo-bar"`) | Rename to avoid patterns that produce awkward camelCase |
| "Invalid field names found in typed controller route types" | A `fields` constraint (in `returns` or an argument type, at any depth) has a name with `_1` or `?`, or one that isn't a valid identifier — or a type's `typescript_field_names/0` maps a field to such a name | Rename the field (or fix the mapping) — route bodies are sent as-is, so there is no route-level name mapping. Spark only warns at compile time; codegen fails |
| `allow_nil?: true` on always-present path param | Path param always provided by router | Set `allow_nil?: false` on the argument |
| `allow_nil?: false` on sometimes-present path param | Path param only at some mounts | Set `allow_nil?: true` (default) on the argument |
| "AshTypescript.TypedChannel is being used in module X without `use Phoenix.Channel`" | Typed channel module isn't a Phoenix channel, so payload interception can't be injected | Add `use Phoenix.Channel` and a `join/3` to the module |
| "No publication with event X found" | Typed channel event doesn't match any publication | Check `event:` option on the resource's `pub_sub` block |
| "Duplicate event names found in typed_channel" | Same event name across resources in one channel | Use unique event names per channel |
| "Event X on Y in typed channel Z has payload type T, which is not pushed as a JSON object" | Typed channel publication `returns` is a scalar, enum or array — Phoenix only pushes map payloads | Return a map: `calculate :title_payload, :auto, expr(%{title: title})` with `transform: :title_payload`, or `returns: :map` with `fields` |
| "Payload type name conflict" | Same event name across different channels maps to different TS types | Rename events or ensure same `returns` type |
| Channel `unknown` payload type | Publication missing `returns` type (no `transform :calc` or explicit `returns`) | Use `transform :some_calc` with an `:auto`-typed calculation (recommended), or add explicit `returns:` |
| "not `public?`" error on RPC action | Action has `public? false` | Set `public? true` on the action or remove it from `typescript_rpc` |
| "not `public?`" error on read_action | `read_action` has `public? false` | Set `public? true` on the read action |
| "not `public?`" error on relationship read action | Relationship destination's read action has `public? false` | Set `public? true` on the destination's read action |

## RPC Resource Warnings

AshTypescript provides compile-time warnings for potential RPC configuration issues:

### Warning: Resources with Extension but Not in RPC Config
**Message:** `⚠️  Found resources with AshTypescript.Resource extension but not listed in any domain's typescript_rpc block`

**Cause:** Resource has `AshTypescript.Resource` extension but isn't configured in any `typescript_rpc` block

**Solutions:**
- Add resource to a domain's `typescript_rpc` block, OR
- Remove `AshTypescript.Resource` extension if not needed, OR
- Disable warning: `config :ash_typescript, warn_on_missing_rpc_config: false`

### Warning: Non-RPC Resources Referenced by RPC Resources
**Message:** `⚠️  Found non-RPC resources referenced by RPC resources`

**Cause:** RPC resource references another resource (in an attribute, calculation, aggregate, or relationship — directly or transitively) that isn't itself configured as RPC. The warning lists each referencer as `Referenced by: - <Resource> (relationship :name)` where attribution is available.

**Solutions:**
- Add referenced resource to `typescript_rpc` block if it should be accessible, OR
- Leave as-is if resource is intentionally internal-only, OR
- Disable warning: `config :ash_typescript, warn_on_non_rpc_references: false`

### Typed Channel Warnings

Two additional compile-time warnings cover typed channels (both default to enabled):

- `config :ash_typescript, warn_on_non_public_publications: false` — silences warnings about publications that are not `public?`
- `config :ash_typescript, warn_on_missing_channel_returns: false` — silences warnings about publications with no resolvable `returns` type

**Note:** All of these warnings can be independently configured. See [Configuration Reference](documentation/reference/configuration.md#rpc-resource-warnings) for details.

## Typed Controller Configuration

When `typed_controllers`, `router`, and `routes_output_file` are configured, `mix ash_typescript.codegen` generates typed TypeScript route helpers alongside RPC types.

**Configuration:**
```elixir
config :ash_typescript,
  typed_controllers: [MyApp.Session],         # TypedController modules
  router: MyAppWeb.Router,                    # Phoenix router for path introspection
  routes_output_file: "assets/js/routes.ts",  # Output file for route helpers
  typed_controller_mode: :full,               # :full (default) or :paths_only
  typed_controller_base_path: ""              # Base URL prefix (string or {:runtime_expr, "..."})
```

**Modes:** `:full` generates path helpers + typed fetch functions for mutations. `:paths_only` generates only path helpers.

**Base path:** When set (e.g., `"https://api.example.com"` or `{:runtime_expr, "AppConfig.getBasePath()"}`), all generated route URLs are prefixed with `_basePath`. Uses the same `{:runtime_expr, "..."}` pattern as RPC endpoints.

**Implementation:** `lib/ash_typescript.ex` (`typed_controllers/0`, `router/0`, `routes_output_file/0`, `typed_controller_mode/0`, `typed_controller_base_path/0`) + `lib/mix/tasks/ash_typescript.codegen.ex` + `lib/ash_typescript/typed_controller/`

## Typed Channel Configuration

When `typed_channels` and `typed_channels_output_file` are configured, `mix ash_typescript.codegen` generates typed TypeScript event subscription helpers alongside RPC types.

**Configuration:**
```elixir
config :ash_typescript,
  typed_channels: [MyApp.OrgChannel],                       # TypedChannel modules
  typed_channels_output_file: "assets/js/ash_typed_channels.ts"  # Output file for channel functions
```

Channel types (branded types, payload aliases, event maps) are appended to `ash_types.ts`. Channel functions (factory, subscription helpers) go into the separate `typed_channels_output_file`.

**Implementation:** `lib/ash_typescript.ex` (`typed_channels/0`, `typed_channels_output_file/0`) + `lib/ash_typescript/typed_channel/` + `lib/ash_typescript/codegen/orchestrator.ex`

## JSON Manifest (Machine-Readable)

When `json_manifest_file` is configured, `mix ash_typescript.codegen` generates a machine-readable JSON manifest alongside the TypeScript output. This manifest contains structured metadata about every RPC action (function names, types, pagination, variants) and typed controller routes, enabling third-party packages to build typed wrappers (e.g., TanStack Query integrations) without coupling to ash_typescript internals.

**Configuration:**
```elixir
config :ash_typescript,
  json_manifest_file: "assets/js/ash_rpc_manifest.json",
  json_manifest_filename_format: :relative  # :relative (default) | :absolute | :basename
```

- `json_manifest_filename_format` controls the `filename` field in each `files` entry. `importPath` (no `.ts`, for TypeScript imports) is always relative to the manifest.
- The manifest includes a `"version": "1.0"` field using semver for consumer compatibility detection.
- The manifest is written independently of other file changes — it's always generated if the file doesn't exist or content changed.

**Implementation:** `lib/ash_typescript/rpc.ex` (`json_manifest_file/0`, `json_manifest_filename_format/0`) + `lib/ash_typescript/rpc/codegen/json_manifest_generator.ex` + `lib/mix/tasks/ash_typescript.codegen.ex`

## Always Regenerate Mode

When `config :ash_typescript, always_regenerate: true` is set, `mix ash_typescript.codegen --dev --check` writes files directly instead of raising `Ash.Error.Framework.PendingCodegen`. `AshPhoenix.Plug.CheckCodegenStatus` passes `--dev --check` automatically, so this avoids the stale codegen error page and regenerates files on every development request; plain `--check` (CI) still raises.

**Configuration:** `config :ash_typescript, always_regenerate: true` (default: `false`)
**Implementation:** `lib/ash_typescript.ex` (`always_regenerate?/0`) + `lib/mix/tasks/ash_typescript.codegen.ex`

## Testing Workflow

```bash
mix test.codegen                     # Generate types
cd test/ts && npm run compileGenerated # Validate compilation
npm run compileGeneratedRoutes       # Validate generated route helpers
npm run compileGeneratedTypedChannels # Validate generated typed channels
npm run compileShouldPass            # Test valid patterns (type-level)
npm run compileShouldFail            # Test invalid patterns fail (type-level)
npm run testZod                      # Run generated Zod schemas at runtime
npm run testValibot                  # Run generated Valibot schemas at runtime
mix test                             # Run Elixir tests (do NOT prefix with MIX_ENV=test)
```

## Safety Checklist

- ✅ Always validate TypeScript compilation after changes
- ✅ Test both valid and invalid usage patterns
- ✅ Use test environment for all AshTypescript commands
- ✅ Write proper tests for debugging (no one-off shell commands)
- ✅ Check [architecture-decisions.md](agent-docs/architecture-decisions.md) for context on current patterns

---
**🎯 Primary Goal**: Generate type-safe TypeScript clients from Ash resources with full feature support and optimal developer experience.

<!-- usage-rules-start -->
<!-- ash-start -->
## ash usage
_A declarative, extensible framework for building Elixir applications._

@deps/ash/usage-rules.md
<!-- ash-end -->
<!-- ash:actions-start -->
## ash:actions usage
@deps/ash/usage-rules/actions.md
<!-- ash:actions-end -->
<!-- ash:aggregates-start -->
## ash:aggregates usage
@deps/ash/usage-rules/aggregates.md
<!-- ash:aggregates-end -->
<!-- ash:authorization-start -->
## ash:authorization usage
@deps/ash/usage-rules/authorization.md
<!-- ash:authorization-end -->
<!-- ash:calculations-start -->
## ash:calculations usage
@deps/ash/usage-rules/calculations.md
<!-- ash:calculations-end -->
<!-- ash:code_interfaces-start -->
## ash:code_interfaces usage
@deps/ash/usage-rules/code_interfaces.md
<!-- ash:code_interfaces-end -->
<!-- ash:code_structure-start -->
## ash:code_structure usage
@deps/ash/usage-rules/code_structure.md
<!-- ash:code_structure-end -->
<!-- ash:data_layers-start -->
## ash:data_layers usage
@deps/ash/usage-rules/data_layers.md
<!-- ash:data_layers-end -->
<!-- ash:exist_expressions-start -->
## ash:exist_expressions usage
@deps/ash/usage-rules/exist_expressions.md
<!-- ash:exist_expressions-end -->
<!-- ash:generating_code-start -->
## ash:generating_code usage
@deps/ash/usage-rules/generating_code.md
<!-- ash:generating_code-end -->
<!-- ash:migrations-start -->
## ash:migrations usage
@deps/ash/usage-rules/migrations.md
<!-- ash:migrations-end -->
<!-- ash:query_filter-start -->
## ash:query_filter usage
@deps/ash/usage-rules/query_filter.md
<!-- ash:query_filter-end -->
<!-- ash:querying_data-start -->
## ash:querying_data usage
@deps/ash/usage-rules/querying_data.md
<!-- ash:querying_data-end -->
<!-- ash:relationships-start -->
## ash:relationships usage
@deps/ash/usage-rules/relationships.md
<!-- ash:relationships-end -->
<!-- ash:signals-start -->
## ash:signals usage
@deps/ash/usage-rules/signals.md
<!-- ash:signals-end -->
<!-- ash:temporal-start -->
## ash:temporal usage
@deps/ash/usage-rules/temporal.md
<!-- ash:temporal-end -->
<!-- ash:testing-start -->
## ash:testing usage
@deps/ash/usage-rules/testing.md
<!-- ash:testing-end -->
<!-- ash_authentication-start -->
## ash_authentication usage
_Authentication extension for the Ash Framework._

@deps/ash_authentication/usage-rules.md
<!-- ash_authentication-end -->
<!-- ash_phoenix-start -->
## ash_phoenix usage
_Utilities for integrating Ash and Phoenix_

@deps/ash_phoenix/usage-rules.md
<!-- ash_phoenix-end -->
<!-- ash_phoenix:best_practices-start -->
## ash_phoenix:best_practices usage
@deps/ash_phoenix/usage-rules/best_practices.md
<!-- ash_phoenix:best_practices-end -->
<!-- ash_phoenix:debugging_form_submissions-start -->
## ash_phoenix:debugging_form_submissions usage
@deps/ash_phoenix/usage-rules/debugging_form_submissions.md
<!-- ash_phoenix:debugging_form_submissions-end -->
<!-- ash_phoenix:error_handling-start -->
## ash_phoenix:error_handling usage
@deps/ash_phoenix/usage-rules/error_handling.md
<!-- ash_phoenix:error_handling-end -->
<!-- ash_phoenix:form_integration-start -->
## ash_phoenix:form_integration usage
@deps/ash_phoenix/usage-rules/form_integration.md
<!-- ash_phoenix:form_integration-end -->
<!-- ash_phoenix:nested_forms-start -->
## ash_phoenix:nested_forms usage
@deps/ash_phoenix/usage-rules/nested_forms.md
<!-- ash_phoenix:nested_forms-end -->
<!-- ash_phoenix:union_forms-start -->
## ash_phoenix:union_forms usage
@deps/ash_phoenix/usage-rules/union_forms.md
<!-- ash_phoenix:union_forms-end -->
<!-- ash_postgres-start -->
## ash_postgres usage
_The PostgreSQL data layer for Ash Framework_

@deps/ash_postgres/usage-rules.md
<!-- ash_postgres-end -->
<!-- ash_postgres:advanced_features-start -->
## ash_postgres:advanced_features usage
@deps/ash_postgres/usage-rules/advanced_features.md
<!-- ash_postgres:advanced_features-end -->
<!-- ash_postgres:best_practices-start -->
## ash_postgres:best_practices usage
@deps/ash_postgres/usage-rules/best_practices.md
<!-- ash_postgres:best_practices-end -->
<!-- ash_postgres:check_constraints-start -->
## ash_postgres:check_constraints usage
@deps/ash_postgres/usage-rules/check_constraints.md
<!-- ash_postgres:check_constraints-end -->
<!-- ash_postgres:configuration-start -->
## ash_postgres:configuration usage
@deps/ash_postgres/usage-rules/configuration.md
<!-- ash_postgres:configuration-end -->
<!-- ash_postgres:custom_indexes-start -->
## ash_postgres:custom_indexes usage
@deps/ash_postgres/usage-rules/custom_indexes.md
<!-- ash_postgres:custom_indexes-end -->
<!-- ash_postgres:custom_sql_statements-start -->
## ash_postgres:custom_sql_statements usage
@deps/ash_postgres/usage-rules/custom_sql_statements.md
<!-- ash_postgres:custom_sql_statements-end -->
<!-- ash_postgres:foreign_keys-start -->
## ash_postgres:foreign_keys usage
@deps/ash_postgres/usage-rules/foreign_keys.md
<!-- ash_postgres:foreign_keys-end -->
<!-- ash_postgres:migrations-start -->
## ash_postgres:migrations usage
@deps/ash_postgres/usage-rules/migrations.md
<!-- ash_postgres:migrations-end -->
<!-- ash_postgres:multitenancy-start -->
## ash_postgres:multitenancy usage
@deps/ash_postgres/usage-rules/multitenancy.md
<!-- ash_postgres:multitenancy-end -->
<!-- ex_check-start -->
## ex_check usage
_ex_check_

@deps/ex_check/usage-rules.md
<!-- ex_check-end -->
<!-- igniter-start -->
## igniter usage
_A code generation and project patching framework_

@deps/igniter/usage-rules.md
<!-- igniter-end -->
<!-- sobelow-start -->
## sobelow usage
_Security-focused static analysis for Elixir & the Phoenix framework_

@deps/sobelow/usage-rules.md
<!-- sobelow-end -->
<!-- spark-start -->
## spark usage
_Generic tooling for building DSLs_

@deps/spark/usage-rules.md
<!-- spark-end -->
<!-- usage_rules-start -->
## usage_rules usage
_A config-driven dev tool for Elixir projects to manage AGENTS.md files and agent skills from dependencies_

@deps/usage_rules/usage-rules.md
<!-- usage_rules-end -->
<!-- usage_rules:elixir-start -->
## usage_rules:elixir usage
@deps/usage_rules/usage-rules/elixir.md
<!-- usage_rules:elixir-end -->
<!-- usage_rules:otp-start -->
## usage_rules:otp usage
@deps/usage_rules/usage-rules/otp.md
<!-- usage_rules:otp-end -->
<!-- usage-rules-end -->
