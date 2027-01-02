<!--
SPDX-FileCopyrightText: 2025 Torkild G. Kjevik
SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs.contributors>

SPDX-License-Identifier: MIT
-->

# AshTypescript Usage Rules

## Quick Reference

**Critical**: Declare a manifest module + `config :ash_typescript, manifest: ...`, add the `AshTypescript.Rpc` extension to the domain and `AshTypescript.Resource` to each exposed resource, mount the routes the client calls (`run_endpoint` / `validate_endpoint`, client-side only; default `/rpc/run` / `/rpc/validate`) on a controller calling `AshRpc.Plug`, run `mix ash_typescript.codegen`
**Runtime**: the server runtime is `AshRpc.*` with `AshTypescript.RpcProfile` (not `AshTypescript.Rpc.run_action`)
**Authentication**: Use `buildCSRFHeaders()` for Phoenix CSRF protection
**Controller Routes**: Use `AshTypescript.TypedController` for controller-style actions with `conn` access
**Typed Channels**: Use `AshTypescript.TypedChannel` for typed PubSub event subscriptions
**Validation**: Always verify generated TypeScript compiles

## Essential Syntax Table

| Pattern | Syntax | Example |
|---------|--------|---------|
| **Domain Setup** | `use Ash.Domain, extensions: [AshTypescript.Rpc]` | Required extension |
| **RPC Action** | `rpc_action :name, :action_name` | `rpc_action :list_todos, :read` |
| **Basic Call** | `functionName({ fields: [...] })` | `listTodos({ fields: ["id", "title"] })` |
| **Field Selection** | `["field1", {"nested": ["field2"]}]` | Relationships in objects |
| **Union Fields** | `{ unionField: ["member1", {"member2": [...]}] }` | Selective union member access |
| **Union Input** | `input: { field: { memberName: value } }` | Wrapped format required (exactly one member key) |
| **Calculation (no args)** | `{ calc: ["field1", ...] }` | Simple nested syntax |
| **Calculation (with args)** | `{ calc: { args: {...}, fields: [...] } }`, or `{ calc: { args: {...} } }` for a scalar result | Args + fields object |
| **Filter Syntax** | `{ field: { eq: value } }` | Always use operator objects |
| **Sort** | `"-field"` or `["-field1", "field2"]` | `-`/`+`/`--`/`++` prefixes; array for multi-field |
| **CSRF Headers** | `headers: buildCSRFHeaders()` | Phoenix CSRF protection |
| **Input Args** | `input: { argName: value }` | Action arguments |
| **Identity (PK)** | `identity: "id-123"` | Primary key lookup |
| **Identity (Named)** | `identity: { email: "a@b.com" }` | Named identity lookup |
| **Identities Config** | `identities: [:_primary_key, :unique_email]` | Allowed lookup methods (identity names, not fields) |
| **Actor-Scoped** | `identities: []` | No identity param needed |
| **Get Action** | `get?: true` or `get_by: [:email]` | Single record lookup |
| **Not Found** | `not_found_error?: false` | Return null instead of error |
| **Custom Fetch** | `customFetch: myFetchFn` | Replace native fetch |
| **Pagination** | `page: { limit: 10 }` | Offset/keyset pagination |
| **Disable Filter** | `enable_filter?: false` | Disable client filtering |
| **Disable Sort** | `enable_sort?: false` | Disable client sorting |
| **Allowed Loads** | `allowed_loads: [:user, comments: [:author]]` | Whitelist loadable fields |
| **Denied Loads** | `denied_loads: [:user]` | Blacklist loadable fields |
| **Field Mapping** | `field_names [field_1: "field1"]` | Map invalid field names |
| **Arg Mapping** | `argument_names [action: [arg_1: "arg1"]]` | Map invalid arg names |
| **Type Mapping** | `def typescript_field_names, do: [...]` | NewType/TypedStruct callback (ignored on resources; use `field_names`) |
| **Metadata Config** | `show_metadata: [:field1]` | Control metadata exposure |
| **Metadata Mapping** | `metadata_field_names: [field_1: "field1"]` | Map metadata names |
| **Metadata (Read)** | `metadataFields: ["field1"]` | Merged into records |
| **Metadata (Mutation)** | `metadataFields: ["field1"]` → `result.metadata.field1` | Separate metadata field (typed only for the requested names) |
| **Domain Namespace** | `typescript_rpc do namespace "api"` | Default for all resources (strings only) |
| **Resource Namespace** | `resource X do namespace "todos"` | Override domain default |
| **Action Namespace** | `namespace: "custom"` | Override resource default |
| **Enable Namespaces** | `config :ash_typescript, enable_namespace_files: true` | Required — namespaces emit no files without it |
| **Deprecation** | `deprecated: true` or `"message"` | Mark action deprecated |
| **Related Actions** | `see: [:create_todo]` | Link in JSDoc |
| **Description** | `description: "Custom desc"` | Override JSDoc description |
| **Channel Function** | `actionNameChannel({channel, resultHandler})` | Phoenix channel RPC |
| **Validation Fn** | `validateActionName({...})` | Validates on the server without running the action; needs `generate_validation_functions: true` (client-side: Zod/Valibot schemas) |
| **Scalar Custom Type** | manifest `custom_types do scalar Mod, :integer, constraints: [min: 1] end`, or `def typescript_type, do: "number"` on a type you own | Hand-rolled single-value type; `ts_type`/`zod`/`valibot` replace the generated ones. `import_into_generated` only for TypeScript you maintain yourself |
| **Map-Like Custom Type** | `def typescript_fields, do: [primary: [type: :string]]`, or a manifest `map Mod do field :a, :string end` | `:map`/composite type; select `{ palette: ["primary"] }` |
| **Custom Types In The Manifest** | manifest `custom_types do scalar Mod, :string; map Mod do field :a, :string end end` | Works for types you own and dependencies'; replaces the removed `type_mapping_overrides` / `zod_`/`valibot_mapping_overrides` config |
| **Scalar Alias** | `scalar Mod, :string, ts_alias: "Email"` or `def typescript_type_alias, do: "Email"` | Exports `type Email = string` once, referenced at every use; zod/valibot stay inline. Combines with `typescript_type/0` / `ts_type` (the alias body). An MFA `ts_alias` needs an MFA `ts_type` |
| **NewType Alias** | `map MyApp.Types.Address` (no fields; joined name) / `map Mod, ts_alias: "Address"`, or `def typescript_type_alias, do: "Address"` | Opts an `Ash.TypedStruct` / NewType with fields into an alias (+ `AddressInput`, named schemas) like a declared type; never with fields or `zod`/`valibot` on the entry, and an aliased one can't export `typescript_type/0` |
| **Custom Type Alias** | `import type { Money, ThemeInput } from "./ash_rpc"` | A declared map-like custom type is exported as `Money` (and `ThemeInput` when its input shape differs), with schemas `MoneyZodSchema` / `MoneyValibotSchema`; import it instead of redeclaring it. The alias is a `map` entry's `ts_alias "…"`, else the type's `typescript_type_alias/0`, else the joined module name (`SomeLibCoordinates`); schemas are the alias plus the suffix |
| **Typed Controller** | `use AshTypescript.TypedController` | Controller-style routes |
| **Controller Module** | `typed_controller do module_name MyWeb.Ctrl` | Generated controller module |
| **Verb Shortcut** | `get :auth do run fn ... end end` | Preferred route syntax |
| **Positional Method** | `route :login, :post do run fn ... end end` | Method as 2nd arg |
| **Default GET** | `route :home do run fn ... end end` | Method defaults to :get |
| **Route Argument** | `argument :code, :string, allow_nil?: false` | Colocated in route |
| **Array Argument** | `argument :tags, {:array, :string}` | Any Ash type form, arrays included |
| **Route Schema Names** | `zod_schema_name "x"` / `valibot_schema_name "x"` | Avoid collisions with RPC action schemas |
| **Route Namespace** | `namespace "auth"` | Inside typed_controller or route do block |
| **Route Description** | `description "..."` | JSDoc on route (inside do block) |
| **Route Deprecated** | `deprecated true` | Deprecation notice (inside do block) |
| **Route @see Tags** | `see [:auth, :logout]` | JSDoc `@see` cross-references |
| **Typed Controllers** | `use AshTypescript.Manifest, typed_controllers: [M]` | On the manifest module (not config) |
| **Router Config** | `config :ash_typescript, router: MyWeb.Router` | Path introspection |
| **Routes Output** | `config :ash_typescript, routes_output_file: "routes.ts"` | Route file path |
| **Paths-Only Mode** | `config :ash_typescript, typed_controller_mode: :paths_only` | Skip fetch functions |
| **GET Query Params** | `argument :q, :string, allow_nil?: false` on GET route | Becomes `?q=value`; arrays become `?tags[]=a&tags[]=b` |
| **Route Validation Schemas** | Zod/Valibot schemas for any route with non-path args | Emitted into `ash_zod.ts` / `ash_valibot.ts`, GET included |
| **Typed Channel** | `use AshTypescript.TypedChannel` | Server-push event subscriptions |
| **Channel Topic** | `typed_channel do topic "org:*"` | Wildcard or static topic |
| **Channel Resource** | `resource MyApp.Post do publish :event end` | Declare events per resource |
| **Channel Create** | `createOrgChannel(socket, suffix)` | Factory with branded type |
| **Channel Subscribe** | `onOrgChannelMessages(channel, handlers)` | Multi-event subscription |
| **Channel Unsubscribe** | `unsubscribeOrgChannel(channel, refs)` | Cleanup all refs |
| **Typed Channels** | `use AshTypescript.Manifest, typed_channels: [M]` | On the manifest module (not config) |
| **Channels Output** | `config :ash_typescript, typed_channels_output_file: "..."` | Channel functions file |
| **JSON Manifest** | `config :ash_typescript, json_manifest_file: "manifest.json"` | Machine-readable action metadata |
| **Manifest Filename** | `json_manifest_filename_format: :relative` | `:relative`, `:absolute`, or `:basename` |

## Action Feature Matrix

| Action Type | Fields | Filter | Page | Sort | Input | Identity |
|-------------|--------|--------|------|------|-------|----------|
| **read** | ✓ | ✓* | ✓ | ✓* | ✓ | - |
| **read (get?/get_by)** | ✓ | - | - | - | ✓ | - |
| **create** | ✓ | - | - | - | ✓ | - |
| **update** | ✓ | - | - | - | ✓† | ✓ |
| **destroy** | - | - | - | - | ✓ | ✓ |

*Can be disabled with `enable_filter?: false` / `enable_sort?: false`

†Update `input` is optional (`input?:`) unless the action requires attributes (`require_attributes`) or has required arguments.

## Core Patterns

### Basic Setup

Requires Elixir 1.18+. Required pieces: a manifest module, the `manifest:` config, a domain with the RPC extension, the `AshTypescript.Resource` extension on each resource it exposes, and an RPC controller with routes. `mix igniter.install ash_typescript` scaffolds all but the domain and resources.

```elixir
# 1. Manifest module (required — codegen and runtime read all shape from it)
defmodule MyApp.AshTypescriptManifest do
  use AshTypescript.Manifest, otp_app: :my_app
end

# 2. config/config.exs
config :ash_typescript, manifest: MyApp.AshTypescriptManifest

# 3. Domain with RPC actions
defmodule MyApp.Domain do
  use Ash.Domain, extensions: [AshTypescript.Rpc]

  typescript_rpc do
    resource MyApp.Todo do
      rpc_action :list_todos, :read
      rpc_action :create_todo, :create
      rpc_action :update_todo, :update
    end
  end
end

# 4. Each resource in typescript_rpc
defmodule MyApp.Todo do
  use Ash.Resource, domain: MyApp.Domain, extensions: [AshTypescript.Resource]

  typescript do
    type_name "Todo"
  end
end
```

### Server Endpoints

```elixir
# RPC controller: AshRpc.Plug sends the JSON response itself. Errors an action returns are
# HTTP 200; an exception gets its own status (usually 500), an RPC failure as body, and is reraised.
# Pass your own profile here if you have one (the installer creates MyApp.RpcProfile)
defmodule MyAppWeb.AshTypescriptRpcController do
  use MyAppWeb, :controller

  def run(conn, _params), do: AshRpc.Plug.run(conn, AshTypescript.RpcProfile)
  def validate(conn, _params), do: AshRpc.Plug.validate(conn, AshTypescript.RpcProfile)
end

# Router: mount them at the paths the client calls (run_endpoint /
# validate_endpoint, client-side only; defaults shown).
# Under :browser the client must send buildCSRFHeaders()
scope "/", MyAppWeb do
  pipe_through :browser
  post "/rpc/run", AshTypescriptRpcController, :run
  post "/rpc/validate", AshTypescriptRpcController, :validate
end

# Channel RPC (generate_phx_channel_rpc_actions: true): injects handle_in "run" / "validate"
defmodule MyAppWeb.AshTypescriptRpcChannel do
  use Phoenix.Channel
  use AshRpc.Channel, profile: AshTypescript.RpcProfile

  @impl true
  def join("ash_typescript_rpc:" <> _id, _payload, socket), do: {:ok, socket}
end
```

| Call from Elixir | Syntax |
|------------------|--------|
| Run an RPC action | `AshRpc.run_action(AshTypescript.RpcProfile, conn_or_socket, params)` (`params` as the client sends them) |
| Validate | `AshRpc.validate_action(AshTypescript.RpcProfile, conn_or_socket, params)` |
| No conn or socket (LiveView, job) | pass `%AshRpc.Context{actor: user, tenant: tenant}` as the source |
| Typed query | `AshTypescript.run_typed_query(:name, %{}, conn)` (`params` required: `:input`, `:page`, `:filter`, `:sort`; runs with the manifest module's `rpc_profile:`, or the `profile:` option) |
| Your own profile | `use AshTypescript.RpcProfile` in your module, override callbacks (`super` works), pass it in place of `AshTypescript.RpcProfile`, and for typed queries name it on the manifest module (`rpc_profile: MyApp.RpcProfile`). Each endpoint can have its own |
| More error detail, in development only | `show_error_details?/0`, `show_policy_breakdowns?/0`, `show_raised_errors?/0` return `true` in the endpoint's profile (installer: `config :my_app, rpc_debug_errors?: true` in `dev.exs`) |

All return client-formatted maps (`%{"success" => true, "data" => ...}` / `%{"success" => false, "errors" => [...]}`), never tuples. Actor, tenant and context come from the conn (`Ash.PlugHelpers`) or `socket.assigns[:ash_actor | :ash_tenant | :ash_context]`.

### Typed Queries (Server-Side Rendering)

```elixir
typescript_rpc do
  resource MyApp.Todo do
    typed_query :dashboard_todos, :read do
      ts_result_type_name "DashboardTodosResult"   # default: name in PascalCase + Result
      ts_fields_const_name "dashboardTodos"         # default: the formatted name
      fields [:id, :title, %{user: [:name]}]       # internal (Elixir) names
    end
  end
end
```

Codegen emits the `DashboardTodosResult` type and a `dashboardTodos` fields const (to re-fetch with the same fields from the client); the server runs it with `AshTypescript.run_typed_query(:dashboard_todos, %{}, conn)`.

### TypeScript Usage

Every RPC result is a discriminated union — `{ success: true; data } | { success: false; errors }`. Narrow on `success` before accessing `data`.

```typescript
// Read with all features
const todos = await listTodos({
  fields: ["id", "title", { user: ["name"] }],
  filter: { completed: { eq: false } },
  page: { limit: 10 },
  sort: "-createdAt",
  headers: buildCSRFHeaders()
});
if (todos.success) console.log(todos.data);

// Update requires identity
await updateTodo({
  identity: "todo-123",
  input: { title: "Updated" },
  fields: ["id", "title"]
});

// Phoenix channel
createTodoChannel({
  channel: myChannel,
  input: { title: "New" },
  fields: ["id"],
  resultHandler: (r) => {
    if (r.success) console.log(r.data);
    else console.error(r.errors);
  }
});
```

### Field Name Mapping (Invalid Names)

```elixir
# Resource attributes/calculations
typescript do
  type_name "Todo"
  field_names [field_1: "field1", is_active?: "isActive"]
  argument_names [search: [filter_1: "filter1"]]
end

# Custom types (NewType, TypedStruct, map constraints)
def typescript_field_names, do: [field_1: "field1"]

# Metadata fields
rpc_action :read_todo_with_meta, :read_with_meta,
  metadata_field_names: [meta_1: "meta1"]
```

## Typed Controller (Route Helpers)

### When to Use

| Use Case | Extension |
|----------|-----------|
| Data operations with field selection, filtering, pagination | `AshTypescript.Rpc` + `AshTypescript.Resource` |
| Controller actions (Inertia renders, redirects, file downloads) | `AshTypescript.TypedController` |

### Setup

```elixir
defmodule MyApp.Session do
  use AshTypescript.TypedController

  typed_controller do
    module_name MyAppWeb.SessionController

    # Verb shortcut (preferred)
    get :auth do
      run fn conn, _params -> render_inertia(conn, "Auth") end
    end

    # Verb shortcut with args
    post :login do
      see [:auth, :logout]
      run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "OK") end
      argument :code, :string, allow_nil?: false
      argument :remember_me, :boolean
    end

    # Positional method arg
    route :logout, :post do
      run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "OK") end
    end

    # Default method (GET when omitted)
    route :home do
      run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "Home") end
    end
  end
end
```

### Generated TypeScript

```typescript
// GET → path helper
authPath()                          // → "/auth"

// GET with query args → path with query params
searchPath({ q: "test", page: 1 }) // → "/search?q=test&page=1"

// POST → typed async function (plus loginPath())
login({ code: "abc" }, { headers: { "X-CSRF-Token": token } })

// Route with `returns` → {Route}Result type; in :full mode a GET route then gets a fetch function too
const res = await currentUser();   // Promise<TypedControllerResponse<CurrentUserResult>>
if (res.ok) { const user = await res.json(); }

// PATCH with path params + input
updateProvider({ provider: "github" }, { enabled: true })
```

**Function parameter order**: `path` (if path params) → `input` (or `query` for a GET) → `config?: TypedControllerConfig`

**Typed responses**: declare `returns` (+ `constraints`) on a route and respond with `AshTypescript.TypedController.json/2`, which sends the declared fields under their client names:

```elixir
get :current_user do
  returns :map
  constraints fields: [user_id: [type: :uuid, allow_nil?: false]]
  run fn conn, _params -> AshTypescript.TypedController.json(conn, %{user_id: conn.assigns.user.id}) end
end
```

Without `returns`, a mutation's fetch function resolves to a plain `Response` and a GET route only gets a path helper.

**Modes**: `:full`: path helpers, fetch functions and input types. `:paths_only`: no fetch functions or input types. Result types and Zod/Valibot schemas (when enabled) are generated in both.

### Typed Controller Constraints

- Handlers must return `%Plug.Conn{}` directly — no `{:ok, conn}` wrapping
- Multi-mount requires unique `as:` options on scopes for disambiguation (one mount may have none: it keeps the unprefixed names)
- Not an Ash resource — standalone Spark DSL with colocated arguments
- The router's verb decides the generated code (fetch function, query string or body); codegen warns when it differs from the DSL method or when the router doesn't mount a route
- Path param `allow_nil?` must match presence: always present → `false`, sometimes present (multi-mount) → `true`
- Arguments follow Ash action-argument semantics: `constraints:` are validated at compile time and enforced at runtime — a failure returns 422 without invoking the handler
- An omitted argument gets its `default`, whatever `allow_nil?` (like a create/update action argument); a sent `null` stays `nil`. An empty string on a non-nilable (`allow_nil?: false`) string argument → 422 `is required`, default or not; on a nilable string argument the handler receives `nil`. Strings are trimmed by default (`trim?`)
- Route arguments accept any Ash type form, including `{:array, inner}`; item constraints go under `constraints: [items: [...]]`. They are plain data like `returns`: no resources, embedded resources, unions or recursive types (use a typed map or an `Ash.TypedStruct`)
- Validation schemas are generated for every route with non-path arguments (GET query params included), not just mutations — they live in the shared `ash_zod.ts`/`ash_valibot.ts`, and the JSON manifest advertises them under `typedControllerRoutes[].types`

## Typed Channel (Event Subscriptions)

### When to Use

| Use Case | Extension |
|----------|-----------|
| Data operations with field selection, filtering, pagination | `AshTypescript.Rpc` + `AshTypescript.Resource` |
| Controller actions (Inertia renders, redirects, file downloads) | `AshTypescript.TypedController` |
| Server pushes events to clients (notifications, updates) | `AshTypescript.TypedChannel` |

### Setup

```elixir
defmodule MyAppWeb.OrgChannel do
  use AshTypescript.TypedChannel
  use Phoenix.Channel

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

Resources must have `pub_sub` publications with matching `event:` names. For typed payloads, use `transform :some_calc` referencing an `:auto`-typed calculation (recommended — Ash derives `returns` automatically), or set `returns:` explicitly. One of them is required, and the payload must be a typed map (see Typed Channel Constraints).

The module must also `use Phoenix.Channel` (compile warning otherwise): the declared events are automatically intercepted and their payloads formatted with the configured `output_field_formatter` before being pushed, so the wire payload matches the generated TypeScript types.

### Generated TypeScript

```typescript
// Create branded channel + subscribe
const channel = createOrgChannel(socket, orgId);

const refs = onOrgChannelMessages(channel, {
  post_created: (payload) => console.log(payload),  // typed payload
  post_updated: (payload) => updatePost(payload),
});

// Single event: onOrgChannelMessage(channel, "post_created", handler)

// Cleanup
unsubscribeOrgChannel(channel, refs);
```

### Topic Patterns

| Topic Pattern | Factory Signature |
|--------------|-------------------|
| `"org:*"` (wildcard) | `createOrgChannel(socket, suffix)` |
| `"global"` (no wildcard) | `createGlobalChannel(socket)` |

### Typed Channel Constraints

- Event names must be unique across all resources in a channel
- Publications need `public?: true` (warning if missing — toggle with `warn_on_non_public_publications`)
- Publications need a `returns` that is a typed map: `transform :some_calc` with an `:auto` map calculation (`expr(%{id: id, title: title})`), or an explicit `returns: :map` with `fields` constraints. A missing `returns`, a scalar, enum, array or untyped payload is a compile error when the manifest compiles
- Route arguments, route `returns` and publication `returns` are plain data: resources, embedded resources, unions and recursive types are rejected at any depth. Declare a typed map and build it from the record (`%{email: user.email}`)
- The branded channel type exposes `on`/`off`/`join`/`leave` — cast to Phoenix's `Channel` if you need anything else (e.g. `push`)
- Channel types go in `ash_types.ts`; channel functions go in `typed_channels_output_file`

## JSON Manifest (Third-Party Integrations)

When `json_manifest_file` is configured, `mix ash_typescript.codegen` generates a machine-readable JSON manifest. This enables third-party packages (e.g., TanStack Query wrappers) to introspect the generated API without coupling to ash_typescript internals.

```elixir
config :ash_typescript,
  json_manifest_file: "assets/js/ash_rpc_manifest.json",
  json_manifest_filename_format: :relative  # :relative | :absolute | :basename
```

The manifest contains:
- **`files`** — generated file locations with `importPath` (for TS imports, always relative, no `.ts`) and `filename` (format controlled by config)
- **`actions`** — every RPC action with: `functionName`, `actionType` (read/create/update/destroy/action), `get`, `namespace`, `resource`, `description`, `types` (result, fields, inferResult, input, config, filterInput — only present when applicable), `pagination`, `enableFilter`, `enableSort`, `variants`/`variantNames`, `deprecated`, `see`, `input` (none/optional/required)
- **`typedControllerRoutes`** — each route with: `functionName`, `method`, `path`, `pathParams`, `mutation`, plus `types` when the route has an input or result type or schemas
- **`resources`** — per-resource relationship query capabilities (`pagination`, `filterable`, `sortable`) for nested relationship query options
- **`version`** — semver string (currently `"1.1"`) for consumer compatibility, and `generatedAt` (date string)

### Consumer Example

```typescript
import manifest from "./ash_rpc_manifest.json";

for (const action of manifest.actions) {
  const isQuery = action.actionType === "read";
  // Import from manifest.files.rpc.importPath
  // Generate queryOptions/mutationOptions wrappers
}
```

## Common Gotchas

| Error Pattern | Fix |
|---------------|-----|
| "No `:manifest` module configured" | Add `config :ash_typescript, manifest: MyApp.AshTypescriptManifest` + define the module (`use AshTypescript.Manifest, otp_app: :my_app`) |
| Missing `extensions: [AshTypescript.Rpc]` | Add to domain |
| Missing `typescript` block on resource | Add `AshTypescript.Resource` extension + `typescript do type_name "X" end` |
| No `rpc_action` declarations | Explicitly declare each action |
| Compile warning or error points at your manifest module | Expected — the RPC checks run when the manifest module compiles, not the domain. Verifier failures are warnings (errors under `--warnings-as-errors`) and fail codegen |
| `UndefinedFunctionError` for `AshTypescript.Rpc.run_action/3` / `validate_action/3` / `run_typed_query/4` | The runtime moved: `AshRpc.run_action(AshTypescript.RpcProfile, conn, params)`, `AshRpc.Plug.run/2` in controllers, `AshTypescript.run_typed_query(name, params, conn)` |
| Filter syntax `{ field: false }` | Use operators: `{ field: { eq: false } }` |
| "Union input must be a map" / "contains multiple member keys" | Wrap union inputs in exactly one member key: `{ memberName: value }` |
| Missing `fields` parameter | Always include `fields: [...]` |
| Get action error on not found | Add `not_found_error?: false` |
| Invalid field name `field_1` or `is_active?` | Add field mapping |
| Identity not found | Check `identities` config; use `{ field: value }` for named |
| Load not allowed/denied | Check `allowed_loads`/`denied_loads` config |
| Channel/validation fn undefined | Enable in config |
| Typed controller 500 error | Handler must return `%Plug.Conn{}`; the controller must be in the manifest module's `typed_controllers:` |
| Typed channel payload unformatted, "is not in the manifest" warning | Add the channel to the manifest module's `typed_channels:` |
| Codegen warning "not listed in the manifest" | Add the named modules to the manifest module's `typed_controllers:` / `typed_channels:` and recompile |
| Routes not generated | List the controller in `use AshTypescript.Manifest, typed_controllers: [...]` and set `router:` in config; `routes_output_file:` auto-derives |
| Multi-mount ambiguity error | Add a unique `as:` to each scope, or leave it off one of them |
| Path param without matching argument | Add `argument :param, :string` to route (with `allow_nil?: false` when it is in the path at every mount) |
| Path param `allow_nil?` mismatch | Always-present → `false`; sometimes-present → `true` |
| Route hooks not firing | Check `typed_controller_import_into_generated` + hook names |
| Typed channel event not found | Event name must match `event:` option on resource's `pub_sub` publication |
| Duplicate channel event names | Use unique event names across all resources in one channel |
| Manifest compile error "publication ... has no `returns`" | Use `transform :some_calc` (an `:auto` map calculation) on the publication, or add explicit `returns: :map` with `fields` and a `transform:` function |
| Manifest compile error "... which is not a typed map" / "returns untyped data" | Channel payloads are typed maps: `returns: :map` with `fields`, and put the value in a field |
| Manifest compile error "... returns / accepts a resource / an embedded resource / a union / a recursive type, at <path>" | Route arguments and route and publication `returns` are plain data: a typed map (built from the record for results), a field per union variant, a fixed depth for recursion; resource input goes through an RPC action |
| "undeclared custom type" / "Undeclared map-like custom types found" | Declare fields: `typescript_fields/0`, a manifest `custom_types` `map`, or `composite_types/1` |
| "Map-like custom types that declare a TypeScript type" | Remove `typescript_type/0` (or the `scalar` entry); TS comes from the fields |
| `requires_field_selection` on a custom type (Money, a `:map` type) | Select sub-fields: `{ price: ["currency", "amount"] }` |
| "Types with colliding TypeScript names found" (compile warning, codegen error), "Duplicate exported type names" / "imports types from ... that it also declares" / "imports names that it also imports from ... or declares" / "is an `import_name`" / "Duplicate Zod schema names detected" (codegen) | Rename the alias (and so its schemas) with `ts_alias "…"` on its `map` or `scalar` entry, or `typescript_type_alias/0` on the type when no entry sets `ts_alias` |
| "These aliased types contain themselves" | Recursive aliased types aren't supported: expand the type to a fixed depth |
| "exports `typescript_type_name/0`, which is now `typescript_type/0`" | Rename the callback to `typescript_type/0` (the alias callback is `typescript_type_alias/0`) |
| "exports `typescript_type_name/0`: remove it; its TypeScript is generated from its fields or members" | A map-like type with declared fields, or a NewType with fields or over a union: remove the callback |
| "is not a TypeScript identifier" / "is a TypeScript reserved word" / "is a global TypeScript name the generated code uses" (under "Type aliases:" in "Invalid generated names found.") | An alias name (`ts_alias`, `typescript_type_alias/0`) must be an identifier that isn't reserved and isn't a global the generated code uses (`Array`, `Promise`, `Record`, …) |
| "is its ts_type, so the alias would alias itself" | A `scalar`'s `ts_alias` can't equal its `ts_type`: remove `ts_alias` or rename it |
| "a `scalar` entry never applies to it" / "is not a scalar (a map, keyword, tuple, struct, union or resource)" | `scalar` entries are for scalar modules over scalar bases: remove it, use a field-less `map` entry for a NewType with fields, or a `map` entry with fields |
| "The result … of the `ts_alias` MFA …" (codegen) | An MFA `ts_alias` returned an invalid, reserved, generated (`UUID`, …) or self-referencing name: return another name or `nil` |
| "a field-less `map` entry is only for an `Ash.Type.NewType` with fields" / "The fields of … come from the type" | Field-less `map` entries only opt NewTypes with fields into an alias; custom types declare their fields, NewTypes don't |
| "exports `typescript_type/0`: remove it; its TypeScript is generated from its fields or members" | A NewType with fields or over a union can't name its TypeScript, aliased or not: remove the callback (opt into an alias to export a name) |
| "an MFA `ts_alias` needs an MFA `ts_type`" / "The TypeScript alias `X` of a scalar has more than one body" | One scalar alias name names one TypeScript type: MFA `ts_alias` with an MFA `ts_type`, a name per body |
| TypedMap field with embedded-resource member: string selection is a TypeScript error | Use nested selection: `{ field: [{ rows: [...] }] }`. The generated types reject the string form (since 0.18); the runtime still accepts it |
| Typed channels not generated | List the channel in `use AshTypescript.Manifest, typed_channels: [...]` and set `typed_channels_output_file:` in config |

## Error Quick Reference

| Error Contains | Fix |
|----------------|-----|
| "No `:manifest` module configured" | Define manifest module + set `manifest:` config |
| "Property does not exist" | Run `mix ash_typescript.codegen` |
| "Property 'fields' is missing" | Add `fields: [...]` |
| "Action not found" | Add `rpc_action` declaration |
| "403 Forbidden" | Use `buildCSRFHeaders()` |
| "Invalid generated names found." | Each line names a field, argument, action, route or alias and its fix: add a mapping (see Field Name Mapping), rename it, or change the named option |
| "a JavaScript reserved word" / "a predefined TypeScript type name" | Rename the route, `rpc_action` or `typed_query` (`:delete` → `:delete_item`), or change the option the line names (`ts_fields_const_name`, `ts_result_type_name`, `zod_schema_name`, `valibot_schema_name`) |
| "load_not_allowed" / "load_denied" | Check load restrictions config |
| "show_metadata contains unknown metadata fields" | Only list fields the action's `metadata` declarations define |
| "allowed_loads contains invalid load paths" | Entries must be loadable public fields; nested entries only under relationships, embedded attributes, unions (member names at the next level: `content: [text: [:display_text]]`) and calculations or aggregates holding a resource, embedded resource or union; nested keys are checked against the destination, embedded or returned resource |
| "allow_nil?: true" + path param | Set `allow_nil?: false` for always-present path params |
| "allow_nil?: false" + sometimes-present | Use `allow_nil?: true` for multi-mount path params |
| "No publication with event X found" | Check `event:` option on resource's `pub_sub` block |
| "Duplicate event names found" | Use unique event names per channel |

## Configuration

```elixir
config :ash_typescript,
  manifest: MyApp.AshTypescriptManifest,   # Required: app-wide manifest module
  output_file: "assets/js/ash_rpc.ts",
  run_endpoint: "/rpc/run",
  validate_endpoint: "/rpc/validate",
  generate_validation_functions: false,
  generate_phx_channel_rpc_actions: false,
  generate_zod_schemas: false,
  generate_valibot_schemas: false,
  require_tenant_parameters: false,
  not_found_error?: true,
  # JSDoc/Manifest
  add_ash_internals_to_jsdoc: false,
  add_ash_internals_to_manifest: false,
  manifest_file: nil,
  json_manifest_file: nil,              # Machine-readable JSON manifest for third-party tools
  json_manifest_filename_format: :relative,  # :relative | :absolute | :basename
  source_path_prefix: nil,  # For monorepos: "backend"
  # Namespace files (namespaces emit nothing unless enabled)
  enable_namespace_files: false,
  namespace_output_dir: nil,             # Defaults to the RPC output file's directory
  enable_controller_namespace_files: false,
  controller_namespace_output_dir: nil,
  # Warnings
  warn_on_missing_rpc_config: true,
  warn_on_non_rpc_references: true,
  warn_on_non_public_publications: true,
  warn_on_unlisted_typed_modules: true,   # typed controllers/channels missing from the manifest
  # Dev codegen behavior
  always_regenerate: false,
  # Imports/Types
  import_into_generated: [%{import_name: "CustomTypes", file: "assets/js/customTypes.ts"}],
  # Typed Controller (route helpers); list controllers on the manifest module
  router: MyAppWeb.Router,
  routes_output_file: "assets/js/routes.ts",
  typed_controller_mode: :full,                # :full or :paths_only
  typed_controller_path_params_style: :object,  # :object or :args
  # typed_controller_base_path: "https://api.example.com",  # or {:runtime_expr, "..."}
  # Optional: lifecycle hooks, custom imports, error handling
  # typed_controller_before_request_hook: "RouteHooks.beforeRequest",
  # typed_controller_after_request_hook: "RouteHooks.afterRequest",
  # typed_controller_hook_context_type: "RouteHooks.RouteHookContext",
  # typed_controller_import_into_generated: [%{import_name: "RouteHooks", file: "assets/js/routeHooks.ts"}],
  # typed_controller_error_handler: {MyApp.ErrorHandler, :handle, []},
  # typed_controller_show_raised_errors: false  # true only in dev
  # Typed Channel (event subscriptions); list channels on the manifest module
  typed_channels_output_file: "assets/js/ash_typed_channels.ts"
```

Not exhaustive — see `documentation/reference/configuration.md` for the full key list.

**Validation schemas**: generated Zod/Valibot string schemas carry `min(1)` whenever the attribute's constraints have `allow_empty?: false` (the Ash default), including nullable and optional fields. Send `null`, not `""`.

## Commands

```bash
mix igniter.install ash_typescript      # Scaffold config, RPC profile, manifest module, RPC controller + routes
mix ash_typescript.codegen              # Generate
mix ash_typescript.codegen --check      # Verify up-to-date (CI)
mix ash_typescript.codegen --dry-run    # Preview
npx tsc ash_rpc.ts --noEmit             # Validate TS
```
