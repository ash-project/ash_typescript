<!--
SPDX-FileCopyrightText: 2025 Torkild G. Kjevik

SPDX-License-Identifier: MIT
-->

# Developer Experience Features

Complete guide to namespace organization, JSDoc generation, manifest generation, and exposing internal Ash metadata for improved discoverability and development workflows.

## Overview

AshTypescript provides several features to improve developer experience:

1. **Namespaces** - Organize RPC actions into logical groups
2. **JSDoc Generation** - Add IDE-discoverable documentation to generated TypeScript
3. **Manifest Generation** - Create Markdown documentation of all RPC actions
4. **Internal Metadata Exposure** - Expose Ash resource and action details for debugging

## Namespaces

### Purpose

Namespaces organize RPC actions into logical groups, improving discoverability in large codebases. They can be configured at three levels with cascading precedence.

### Configuration Levels

**1. Domain Level** - Default namespace for all resources in a domain:

```elixir
defmodule MyApp.Domain do
  use Ash.Domain, extensions: [AshTypescript.Rpc]

  typescript_rpc do
    namespace "api"  # All resources default to "api" namespace

    resource MyApp.Todo do
      rpc_action :list_todos, :read
    end
  end
end
```

**2. Resource Level** - Override for all actions on a specific resource:

```elixir
typescript_rpc do
  namespace "api"

  resource MyApp.Todo do
    namespace "todos"  # Overrides domain namespace for this resource

    rpc_action :list_todos, :read
    rpc_action :create_todo, :create
  end

  resource MyApp.User do
    # Uses domain namespace "api"
    rpc_action :list_users, :read
  end
end
```

**3. Action Level** - Override for a specific action:

```elixir
typescript_rpc do
  namespace "api"

  resource MyApp.Todo do
    namespace "todos"

    rpc_action :list_todos, :read  # Uses "todos"
    rpc_action :admin_list, :read, namespace: "admin"  # Uses "admin"
  end
end
```

### Precedence Order

Action namespace > Resource namespace > Domain namespace > nil

Namespaces are **strings** at all three levels (`namespace "todos"`, `namespace: "admin"`) — the DSL option is `type: :string`, so atoms are rejected at compile time. The namespace value becomes the namespace filename.

### Generated Output

With namespaces enabled, the generated JSDoc includes the namespace:

```typescript
/**
 * List all todos
 *
 * @ashActionType :read
 * @namespace todos
 */
export async function listTodos(...) { ... }
```

### Multi-File Output (Optional)

Enable namespace-based file splitting:

```elixir
config :ash_typescript,
  enable_namespace_files: true,
  namespace_output_dir: "./assets/js/rpc"
```

This generates one file per namespace in `namespace_output_dir` (default: the directory of
the main `output_file`):

- `rpc/todos.ts` — re-exports everything the main output file exports for the "todos"
  namespace's actions (functions, `Input`, `Result`, `Fields`, `Infer…Result`, `Config`,
  `Metadata` types) and their Zod/Valibot schemas **from** the main output file. The names
  come from `AshTypescript.Rpc.Codegen.ActionExports`, the one descriptor of an action's
  exports that the RPC file's function shapes and the JSON manifest also read
- `rpc/admin.ts` — same for "admin"

The main output file is unchanged and does **not** import the namespace files — the
dependency runs namespace-file → main file (`export { listTodos, ... } from "../generated";`).
Each namespace file preserves hand-written code below its
`Custom code below this line is preserved on regeneration` marker.

## JSDoc Generation

### Purpose

Generated TypeScript functions include JSDoc comments that provide IDE discoverability through hover documentation, autocomplete hints, and go-to-definition support.

### Default Output

Every generated RPC function includes basic JSDoc:

```typescript
/**
 * List all todos
 *
 * @ashActionType :read
 */
export async function listTodos(...) { ... }
```

### Exposing Internal Ash Metadata

Enable detailed Ash metadata in JSDoc for development:

```elixir
config :ash_typescript,
  add_ash_internals_to_jsdoc: true
```

This adds:

```typescript
/**
 * List all todos
 *
 * @ashActionType :read
 * @ashResource MyApp.Todo
 * @ashAction :list_todos
 * @ashActionDef lib/my_app/resources/todo.ex
 * @rpcActionDef lib/my_app/domain.ex
 * @namespace todos
 */
export async function listTodos(...) { ... }
```

### JSDoc Tags Reference

| Tag | Description | When Shown |
|-----|-------------|------------|
| `@ashActionType` | Ash action type (`:read`, `:create`, etc.) | Always |
| `@ashResource` | Full Elixir module name | When `add_ash_internals_to_jsdoc: true` |
| `@ashAction` | Internal Ash action name | When `add_ash_internals_to_jsdoc: true` |
| `@ashActionDef` | Source file of Ash action definition | When `add_ash_internals_to_jsdoc: true` |
| `@rpcActionDef` | Source file of RPC action configuration | When `add_ash_internals_to_jsdoc: true` |
| `@namespace` | Action namespace | When namespace is configured |
| `@validation` | Marks validation functions | On validation functions |
| `@typedQuery` | Marks typed query constants | On typed queries |
| `@see` | Related actions | When `see:` option is configured |
| `@deprecated` | Deprecation notice | When `deprecated:` option is configured |

### Source Path Prefix (Monorepos)

For monorepo setups where Elixir code is in a subdirectory:

```elixir
config :ash_typescript,
  source_path_prefix: "backend"
```

Output:

```typescript
/**
 * @ashActionDef backend/lib/my_app/resources/todo.ex
 * @rpcActionDef backend/lib/my_app/domain.ex
 */
```

### Custom Descriptions

Override default descriptions per action:

```elixir
typescript_rpc do
  resource MyApp.Todo do
    rpc_action :list_todos, :read,
      description: "Fetch all todos for the current user"
  end
end
```

When `add_ash_internals_to_jsdoc: true`, the Ash action's description is used as fallback if no RPC description is set.

### Related Actions (`see`)

Link related actions in JSDoc:

```elixir
rpc_action :list_todos, :read,
  see: [:create_todo, :update_todo]
```

Output:

```typescript
/**
 * @see createTodo
 * @see updateTodo
 */
```

### Deprecation Notices

Mark actions as deprecated:

```elixir
rpc_action :old_list, :read,
  deprecated: true

rpc_action :legacy_list, :read,
  deprecated: "Use listTodos instead"
```

Output:

```typescript
/**
 * @deprecated
 */

/**
 * @deprecated Use listTodos instead
 */
```

## JSON Manifest (Machine-Readable)

### Purpose

Generate a machine-readable JSON manifest of all RPC actions and their metadata. This enables third-party packages (e.g., TanStack Query integrations, SWR wrappers, custom codegen tools) to introspect the generated API surface and build typed wrappers without coupling to ash_typescript internals.

### Configuration

```elixir
config :ash_typescript,
  json_manifest_file: "./assets/js/ash_rpc_manifest.json",
  json_manifest_filename_format: :relative  # :relative (default) | :absolute | :basename
```

### Filename Format Options

| Format | Example | Use Case |
|--------|---------|----------|
| `:relative` | `./generated.ts` | Default. Path relative to manifest file location |
| `:absolute` | `/home/user/app/assets/js/generated.ts` | CI/tooling that needs full paths |
| `:basename` | `generated.ts` | When only the filename matters |

Note: `importPath` (used for TypeScript imports) is always relative to the manifest, regardless of this setting.

### Schema

The manifest includes a `version` field (currently `"1.2"`; 1.1 added `resources`; 1.2 made action `resource` the type name, the key of `resources`, and `pagination.required` false when pagination isn't supported) using semver so consumers can detect breaking changes. Additive changes bump the minor version.

### Generated Structure

```json
{
  "version": "1.2",
  "generatedAt": "2026-03-16",
  "files": {
    "rpc": { "importPath": "./generated", "filename": "./generated.ts" },
    "types": { "importPath": "./ash_types", "filename": "./ash_types.ts" },
    "zod": { "importPath": "./ash_zod", "filename": "./ash_zod.ts" },
    "valibot": { "importPath": "./ash_valibot", "filename": "./ash_valibot.ts" },
    "routes": { "importPath": "./routes", "filename": "./routes.ts" },
    "typedChannels": { "importPath": "./ash_typed_channels", "filename": "./ash_typed_channels.ts" }
  },
  "resources": {
    "Todo": {
      "relationships": {
        "comments": { "filterable": true, "pagination": "mixed", "sortable": true }
      }
    }
  },
  "actions": [
    {
      "functionName": "listTodos",
      "actionType": "read",
      "get": false,
      "namespace": "todos",
      "resource": "Todo",
      "description": "Read Todo records",
      "deprecated": false,
      "see": ["createTodo"],
      "input": "optional",
      "types": {
        "result": "ListTodosResult",
        "fields": "ListTodosFields",
        "inferResult": "InferListTodosResult",
        "input": "ListTodosInput",
        "config": "ListTodosConfig",
        "filterInput": "TodoFilterInput"
      },
      "pagination": {
        "supported": true,
        "required": false,
        "offset": true,
        "keyset": true,
        "get": false
      },
      "enableFilter": true,
      "enableSort": true,
      "variants": { "validation": true, "zod": true, "valibot": true, "channel": true, "validationChannel": true },
      "variantNames": {
        "validation": "validateListTodos",
        "zod": "listTodosZodSchema",
        "valibot": "listTodosValibotSchema",
        "channel": "listTodosChannel",
        "validationChannel": "validateListTodosChannel"
      }
    }
  ],
  "typedControllerRoutes": [
    {
      "functionName": "authPath",
      "method": "GET",
      "path": "/auth",
      "pathParams": [],
      "mutation": false
    },
    {
      "functionName": "login",
      "method": "POST",
      "path": "/auth/login",
      "pathParams": [],
      "mutation": true,
      "types": { "input": "LoginInput", "result": "LoginResult", "zod": "loginZodSchema", "valibot": "loginValibotSchema" }
    }
  ]
}
```

Every typed controller route appears in `typedControllerRoutes`, including GET path
helpers (`"mutation": false`). `functionName` is the fetch function when the route
has one (`Codegen.fetch_function?/1`: mutations, and GET routes declaring `returns`,
in `:full` mode), otherwise the path helper. A route carries a `types` object when it has
anything to advertise: `"input"` only for mutation routes in `:full` mode (the named input type
belongs to the fetch function), `"result"` for any route declaring `returns`
(GET included), and `"zod"`/`"valibot"` for **any** route with non-path
arguments — GET query params get schemas too. Routes with nothing to advertise
have no `types` key at all.

The route-level `"zod"` and `"valibot"` names honor a route's `zod_schema_name` /
`valibot_schema_name` overrides; the single sources of truth are
`TypedController.Codegen.route_zod_schema_name/3` and `route_valibot_schema_name/3`
(called with the manifest route, which carries the overrides), shared by the
renderer, namespace re-exports, and the manifests, so they cannot drift. Each
key appears only when the corresponding `generate_*_schemas` config is enabled. (The Markdown manifest adds a Valibot Schema column for actions and
routes when `generate_valibot_schemas` is on.)

### Action Entry Fields

| Field | Type | Description |
|-------|------|-------------|
| `functionName` | string | camelCase function name to import |
| `actionType` | string | `"read"`, `"create"`, `"update"`, `"destroy"`, or `"action"` |
| `get` | boolean | `true` for single-record retrieval actions |
| `namespace` | string\|null | Namespace group if configured |
| `resource` | string | The resource's TypeScript type name (e.g., `"Todo"`), a key of `resources` |
| `description` | string | Human-readable description |
| `deprecated` | false\|true\|string | Deprecation status/message |
| `see` | string[] | Related function names |
| `input` | string | `"none"`, `"optional"`, or `"required"` |
| `types` | object | TypeScript type names (only keys that apply are present) |
| `types.result` | string | Always present. Success/error wrapper type |
| `types.fields` | string | Field selection type. Absent for destroy actions and for generic actions whose return isn't field-selectable (e.g. an unconstrained map) |
| `types.inferResult` | string | Inferred result type. Absent in the same cases as `types.fields` |
| `types.input` | string | Input argument type. Absent when the action has no inputs (the manifest's unified arguments + accepted attributes) |
| `types.config` | string | Pagination config type. Only for optional-pagination reads |
| `types.filterInput` | string | Filter type (per-resource). Only when the function's config takes a `filter`: list reads (not get actions) with filtering enabled |
| `pagination` | object | Pagination capabilities (`required` is false when `supported` is false, as for a get action over a paginated read) |
| `enableFilter` | boolean | Whether client-side filtering is enabled |
| `enableSort` | boolean | Whether client-side sorting is enabled |
| `variants` | object | Which variant functions exist (global config flags) |
| `variantNames` | object | Concrete variant function/schema names |

### Files Section

Each entry in `files` provides two paths:
- `importPath` — relative to the manifest, no `.ts` extension (use directly in TypeScript imports)
- `filename` — format controlled by `json_manifest_filename_format` config

Only files that are actually generated appear (e.g., `zod` is absent if Zod schemas are disabled).

### Resources Section

`resources` (since 1.1) maps each resource's client type name to its `relationships` (many-cardinality relationships to exposed resources only): per relationship, `pagination` (`"none"`, `"offset"`, `"keyset"` or `"mixed"`), `filterable` and `sortable`, the capabilities of nested relationship query options.

### Consumer Example (TanStack Query)

```typescript
import manifest from "./ash_rpc_manifest.json";

// A codegen tool could generate:
for (const action of manifest.actions) {
  const isQuery = action.actionType === "read";
  // Generate queryOptions/mutationOptions wrapper
  // Import function from manifest.files.rpc.importPath
  // Import types from manifest.files.types.importPath
}
```

## Markdown Manifest

### Purpose

Generate a Markdown manifest documenting all RPC actions, useful for:
- API documentation
- Developer onboarding
- Action discovery

### Configuration

```elixir
config :ash_typescript,
  manifest_file: "./docs/RPC_MANIFEST.md",
  add_ash_internals_to_manifest: true
```

### Generated Content

The manifest includes:
- All RPC actions grouped by domain or namespace
- Action types and function names
- Validation functions, Zod schemas, and channel functions (when enabled)
- Descriptions, deprecation notices, and related actions
- Typed queries
- A `## Typed Controller Routes` section (Method / Path / Function / Input Type / Result Type,
  plus Zod Schema / Valibot Schema when enabled) when typed controllers are configured —
  includes GET path helpers
- Valibot Schema and Validation Channel columns in the action tables when those are enabled

### Sample Output

```markdown
# RPC Action Manifest

## Namespace: todos

### Todo

| Function | Action Type | Ash Action | Resource | Validation | Zod Schema | Valibot Schema | Channel | Validation Channel |
|----------|-------------|------------|----------|------------|------------|----------------|---------|--------------------|
| `listTodos` | read | `list` | `MyApp.Todo` | `validateListTodos` | `listTodosZodSchema` | `listTodosValibotSchema` | `listTodosChannel` | `validateListTodosChannel` |
| `createTodo` | create | `create` | `MyApp.Todo` | `validateCreateTodo` | `createTodoZodSchema` | `createTodoValibotSchema` | `createTodoChannel` | `validateCreateTodoChannel` |

- **`listTodos`**: Fetch all todos for the current user
- **`createTodo`**: Create a new Todo | **See also:** `listTodos`

**Typed Queries:**
- `todoFields` → `TodoFieldsResult`: Pre-defined field selection for common use case

## Typed Controller Routes

| Method | Path | Function | Input Type | Result Type | Zod Schema | Valibot Schema |
|--------|------|----------|------------|-------------|------------|----------------|
| GET | /auth | `authPath` | - | - | - | - |
| POST | /auth/login | `login` | LoginInput | LoginResult | `loginZodSchema` | `loginValibotSchema` |
```

Un-namespaced actions appear under `## Default (No Namespace)`, sorted first.

### Grouping Behavior

- **With namespaces**: Actions grouped by namespace
- **Without namespaces**: Actions grouped by domain

### Controlling Manifest Content

The `add_ash_internals_to_manifest` config controls whether internal Ash details are shown:

| Setting | Columns Shown |
|---------|---------------|
| `false` | Function, Action Type |
| `true` | Function, Action Type, Ash Action, Resource |

## Configuration Reference

### All Developer Experience Options

```elixir
config :ash_typescript,
  # JSDoc configuration
  add_ash_internals_to_jsdoc: false,  # Show Ash module/action details in JSDoc
  source_path_prefix: nil,            # Prefix for source file paths (monorepos)

  # Markdown manifest configuration
  manifest_file: nil,                 # Path to generate manifest (nil = disabled)
  add_ash_internals_to_manifest: false,  # Show Ash details in manifest

  # JSON manifest configuration
  json_manifest_file: nil,            # Path to generate JSON manifest (nil = disabled)
  json_manifest_filename_format: :relative,  # :relative | :absolute | :basename

  # Namespace configuration
  enable_namespace_files: false,      # Split output by namespace
  namespace_output_dir: nil           # Directory for namespace files
```

### Development vs Production

**Development Configuration:**

```elixir
# config/dev.exs
config :ash_typescript,
  add_ash_internals_to_jsdoc: true,
  add_ash_internals_to_manifest: true,
  manifest_file: "./docs/RPC_MANIFEST.md"
```

**Production Configuration:**

```elixir
# config/prod.exs
config :ash_typescript,
  add_ash_internals_to_jsdoc: false,
  add_ash_internals_to_manifest: false
```

## Key Files

| File | Purpose |
|------|---------|
| `lib/ash_typescript/rpc/codegen/function_generators/jsdoc_generator.ex` | JSDoc comment generation |
| `lib/ash_typescript/rpc/codegen/manifest_generator.ex` | Markdown manifest generation |
| `lib/ash_typescript/rpc/codegen/json_manifest_generator.ex` | JSON manifest generation |
| `lib/ash_typescript/rpc/codegen/rpc_config_collector.ex` | Namespace resolution and action collection |
| `lib/ash_typescript/rpc.ex` | DSL definitions and config accessors (`json_manifest_file`, `json_manifest_filename_format`) |
| `test/ash_typescript/rpc/namespace_test.exs` | Namespace and JSDoc tests |
| `test/ash_typescript/rpc/json_manifest_generator_test.exs` | JSON manifest tests |
| `test/ash_typescript/rpc/manifest_generator_test.exs`, `manifest_generator_domain_grouped_test.exs` | Markdown manifest tests (namespace and domain grouping) |

## Testing

### Test Workflow

```bash
mix test.codegen                      # Generate TypeScript
cd test/ts && npm run compileGenerated # Verify compilation
mix test test/ash_typescript/rpc/namespace_test.exs  # Run namespace tests
```

### Verifying JSDoc Output

```bash
# Check JSDoc tags in generated file
grep -A 10 "@ashActionType" test/ts/generated.ts | head -30
```

### Verifying Manifest Output

```bash
# Check manifest file was generated
cat test/ts/MANIFEST.md | head -50
```

## Common Patterns

### Namespace Organization by Feature

```elixir
typescript_rpc do
  resource MyApp.Todo do
    namespace "todos"
    rpc_action :list_todos, :read
    rpc_action :create_todo, :create
  end

  resource MyApp.User do
    namespace "users"
    rpc_action :list_users, :read
    rpc_action :get_current_user, :get_current, namespace: "auth"
  end

  resource MyApp.Session do
    namespace "auth"
    rpc_action :login, :create
    rpc_action :logout, :destroy
  end
end
```

### Development-Only Metadata

```elixir
# config/config.exs
config :ash_typescript,
  add_ash_internals_to_jsdoc: Mix.env() == :dev,
  add_ash_internals_to_manifest: Mix.env() == :dev
```

### Monorepo Setup

```elixir
# backend/config/config.exs
config :ash_typescript,
  source_path_prefix: "backend",
  output_file: "../frontend/src/generated/ash_rpc.ts"
```

## Troubleshooting

### JSDoc Not Showing Ash Details

**Problem**: `@ashResource`, `@ashAction`, etc. not appearing in JSDoc

**Solution**: Enable the config:
```elixir
config :ash_typescript, add_ash_internals_to_jsdoc: true
```

### Source Paths Incorrect in Monorepo

**Problem**: Source paths show `lib/...` instead of `backend/lib/...`

**Solution**: Set the prefix:
```elixir
config :ash_typescript, source_path_prefix: "backend"
```

### Manifest Not Generated

**Problem**: No manifest file created

**Solution**: Set the manifest file path:
```elixir
config :ash_typescript, manifest_file: "./docs/RPC_MANIFEST.md"
```

### Namespace Not Appearing in JSDoc

**Problem**: `@namespace` tag missing from JSDoc

**Solution**: Ensure namespace is configured at domain, resource, or action level:
```elixir
typescript_rpc do
  namespace "api"  # Domain level

  resource MyApp.Todo do
    namespace "todos"  # Resource level (overrides domain)

    rpc_action :list, :read, namespace: "custom"  # Action level (overrides resource)
  end
end
```

### Multi-File Output Not Working

**Problem**: All actions in single file despite namespaces

**Solution**: Enable namespace files:
```elixir
config :ash_typescript,
  enable_namespace_files: true,
  namespace_output_dir: "./assets/js/rpc"
```
