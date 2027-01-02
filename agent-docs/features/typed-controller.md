<!--
SPDX-FileCopyrightText: 2025 Torkild G. Kjevik

SPDX-License-Identifier: MIT
-->

# Typed Controller

## Overview

The `AshTypescript.TypedController` DSL generates TypeScript path helpers and typed action functions from standalone Spark modules. It is designed for routes that need full `conn` access (Inertia renders, redirects, file downloads, etc.) rather than the structured RPC pipeline.

**Key distinction**: `AshTypescript.Resource` + `AshTypescript.Rpc` is for data-oriented RPC actions with field selection, filtering, and pagination. `AshTypescript.TypedController` is for controller-style actions where the handler manages the HTTP response directly.

**Important**: `AshTypescript.TypedController` is a standalone Spark DSL — completely independent from `Ash.Resource`. Routes contain colocated arguments and handler functions.

## Architecture

### Four-Layer Design

```
┌─────────────────────────────────────────────────────────┐
│  DSL Layer: AshTypescript.TypedController.Dsl            │
│  - Route definitions with method/run/description/see     │
│  - Colocated arguments inside route entities             │
│  - Controller module_name configuration                  │
│  - Compile-time verification                             │
├─────────────────────────────────────────────────────────┤
│  Generation Layer: Codegen + RouterIntrospector           │
│  - Introspects Phoenix router for actual URL paths       │
│  - Takes typed controllers from the manifest module      │
│  - Handles multi-mount scenarios with scope prefixes     │
│  - Validates path param allow_nil? consistency            │
├─────────────────────────────────────────────────────────┤
│  Static Layer: TypescriptStatic                           │
│  - TypedControllerConfig interface                       │
│  - executeTypedControllerRequest helper function         │
│  - Import statements (Zod, custom imports)               │
│  - Hook context type definition                          │
├─────────────────────────────────────────────────────────┤
│  Rendering Layer: RouteRenderer                           │
│  - GET routes → path helpers (+ fetch fn with returns)   │
│  - Mutation routes → typed async action functions         │
│  - Zod/Valibot schema generation for route inputs        │
│  - Input types from colocated route arguments            │
│  - JSDoc with @see tags, @deprecated                     │
│  - Field name mapping (output_field_formatter)           │
└─────────────────────────────────────────────────────────┘
```

### Compile-Time Controller Generation

The `GenerateController` transformer uses `Module.create/3` to generate a Phoenix controller module at compile time. Each route becomes a controller action function that delegates to `RequestHandler.handle/4`.

```elixir
# Generated at compile time:
defmodule MyAppWeb.SessionController do
  def login(conn, params) do
    AshTypescript.TypedController.RequestHandler.handle(
      conn, MyApp.Session, :login, params
    )
  end
end
```

### Request Handler Flow

`RequestHandler.handle/4` provides the bridge between Phoenix and the route handler:

1. **Look up** the route in the decorated manifest (`AshTypescript.Manifest.Custom.route/3`);
   casting data (type, constraints, `default`) comes from the DSL route. A controller
   missing from the manifest module's `typed_controllers:` has no `%Route{}`: the
   handler raises "is not in the AshTypescript manifest", rescued as a 500
2. **Resolve** top-level keys per source (`resolve_inputs/2`), never from merged params:
   path params by router segment name (`path_input_names`), query and body keys by
   exact client name (`client_input_names`). Keys matching nothing are dropped. An
   argument hit by more than one key or source → 422 `ambiguous_param` (CVE-3217).
3. **Strip** Phoenix-internal params (`_format`, `action`, `controller`, `_*` prefixed; `RequestHandler.dropped_key?/1`). `TypedRoutes.build_route/3` rejects an argument whose client or raw name is one, when the manifest compiles
   after resolution, so a style variant (`Action`) can't re-inject them
4. **Extract** only declared arguments — undeclared params are dropped
5. **Fill** omitted params from the argument's `default` (or `nil`): a literal was cast by
   `FoldArgumentConstraints` at compile time; a zero-arity function or `{m, f, a}` is called
   now and cast (`AshTypescript.TypedController.ArgumentDefault`), raising (a 500) on a bad
   result. An omitted required
   argument (`RouteArgument.required?/1`: `allow_nil?: false` and no `default`) is a 422
   error. Omitted is decided per argument with `Map.fetch/2` on the resolved values: a sent
   `null` is not omitted, so it gets no default
6. **Format + cast** values. `AshRpc.ValueFormatter` (`:input`, a runtime built from
   `AshTypescript.manifest()`, via `format_input/3`) maps nested client keys back by
   exact lookup (a miss → `unknown_input` with the argument's client name first in
   `path`), the same type-driven path RPC inputs use: typed maps and `typescript_field_names`
   (arguments are plain data, so no resources or unions reach it). Untyped maps pass
   through unchanged. Then `Ash.Type.cast_input/3` runs; invalid → 422 error
7. **Apply constraints** via `Ash.Type.apply_constraints/3` — trims strings per `trim?`,
   converts `""` → `nil` under `allow_empty?: false`, and enforces declared constraints
   (`min_length`, `match`, `min`/`max`, …)
8. **Re-check `allow_nil?`** on the constrained value — an argument constrained to `nil`
   (e.g. `""` on a required string) fails with `"is required"`
9. **Dispatch** to handler with atom-keyed params map: `fn.(conn, params)` or `module.run(conn, params)`.
   The route struct is stored in `conn.private[:ash_typescript_route]` for
   `AshTypescript.TypedController.json/2` / `format_result/2`, which format a result with
   `AshRpc.ValueFormatter` (`:output`, the manifest's output formatter) against `route.returns`
10. **Return** the `%Plug.Conn{}` directly — no `{:ok, conn}` wrapping needed

Steps 6–8 mirror Ash's action-argument semantics exactly — the same cast → constrain →
nil-check sequence Ash runs for resource action arguments.

All validation errors are collected in a single pass so the client receives every issue at once.

The output formatter comes from the manifest (`AshTypescript.output_field_formatter/0`
reads it, honouring `AshTypescript.with_manifest/2`), so it is fixed at compile time.
Tests vary it with
`AshTypescript.with_manifest(AshTypescript.Manifest.redecorate(AshTypescript.manifest(), output_formatter: :pascal_case), fn -> ... end)`
rather than `Application.put_env/3`. Errors are formatted with `AshRpc.ErrorFormatter`.
Named types that route arguments and `returns` reference (route-only NewTypes, typed
structs, enums) are collected into `manifest.types` when the manifest builds, so they
are decorated like RPC types. Resources are never collected: arguments and `returns`
are plain data.

Handlers **must** return `%Plug.Conn{}` — for anything else the request handler raises, which is a 500 like any other exception.

**Error transformation:** When `typed_controller_error_handler` is configured, errors are passed through the handler before being sent to the client. The handler is called for both 422 validation errors and 500 server errors. Returning `nil` from the handler suppresses that error.

**Exception handling:** The entire handler is wrapped in a `rescue` block, answered with `Plug.Exception.status/1`. Below 500 the response has that status and a `type` named after the status (`Plug.Conn.Status.reason_atom/1`), logged at debug. A 500 (or higher) is sent and then reraised with its stacktrace, like `AshRpc.Plug` does, so the web server and the app's error reporting see it; the request handler doesn't log it. A failure to send that response (a raising `typed_controller_error_handler`) is logged, and the original exception is still reraised. Tests use `assert_error_sent` or `assert_raise`. The exception's message is sent only when `typed_controller_show_raised_errors` is `true`, since it can carry internals (an `Ecto.NoResultsError` holds its query); otherwise a 4xx carries the status's reason phrase (`"Not Found"`) and a 500 a generic "Internal server error". The same setting gates the message and `vars` of an exception an argument's type returns as its error (`normalize_cast_errors/1`); otherwise that 422 says "is invalid".

### Routes in the Manifest

The manifest module's `typed_controllers:` option is the only source of typed
controllers (no config key; `config :ash_typescript, :typed_controllers` is ignored and
triggers a compile-time warning). `BuildManifest` reads each listed module's DSL routes
with `TypedRouteCollector` into undecorated structs, and `DecorateManifest` runs
`AshTypescript.Manifest.TypedRoutes` (the step between the ash_rpc decorator and
`AshTypescript.Manifest.Decorator`) to decorate their types and compute client names.

- `%AshTypescript.Manifest.Route{}` (`lib/ash_typescript/manifest/route.ex`), keyed
  `{source_module, name}` under `custom.ash_typescript.routes`: `source_module`,
  `controller_module` (the generated Phoenix controller), `name`, `inputs`,
  `client_input_names` (client name → argument), `path_input_names` (segment name →
  argument) and the decorated `returns`
- `%AshTypescript.Manifest.RouteArgument{}`: `name`, `client_name`, decorated `type`,
  `allow_nil?`, `has_default?`. `RouteArgument.required?/1` (not nilable
  and no default) is the one requiredness predicate: the renderer's TS optionality and
  the request handler's `required` error both read it, and an omitted argument with a
  default gets the default whatever `allow_nil?`, like a create/update action argument
  (`Ash.Changeset`); a sent `null` (or `""` that casts to `nil`) stays `nil` and is
  `required` on a non-nilable argument. `allow_nil?` alone only decides `| null`
  (`typed_runtime_source_guard_test.exs` pins the renderer's reads)
- Read with `AshTypescript.Manifest.Custom.route/3` / `routes/1` (`nil` source reads the
  configured manifest and honours `AshTypescript.with_manifest/2`). Two arguments with
  the same client name are a `Spark.Error.DslError` when the manifest compiles
- The manifest has a compile-time edge on every listed module, so a typed controller
  must never read the manifest at compile time
- Codegen's route set comes from `RouteConfigCollector.manifest_routes_config/1`, which
  groups `Custom.routes/1` by source module and fetches each DSL route by name for
  rendering-only options (method, namespace, description, schema names, `see`). The
  router is joined by `controller_module`
- Tests that need other controllers build a scoped manifest with
  `AshTypescript.Test.InlineManifest.build!(typed_controllers: [...])` and pass it with
  `AshTypescript.with_manifest/2`, never `Application.put_env/3`. Formatter variants use
  `AshTypescript.Manifest.redecorate/2`, which also rebuilds the stored routes;
  `AshRpc.Manifest.redecorate/2` would leave them in the old formatter
  (`test/ash_typescript/redecorate_guard_test.exs`)

### Error Response Format

When argument validation or casting fails, the handler returns a **422** response:

```json
{
  "errors": [
    {"field": "code", "message": "is required"},
    {"field": "count", "message": "is invalid"},
    {"field": "username", "message": "length must be greater than or equal to 3"}
  ]
}
```

- Missing required argument → `{"field": "name", "message": "is required"}`
- Empty string on a required string argument → `{"field": "code", "message": "is required"}`
  (constraints null it out before the `allow_nil?` re-check)
- Constraint violation → the Ash constraint message with `%{var}` placeholders
  interpolated (e.g. `"length must be greater than or equal to 3"`)
- Failed type cast → typically `{"field": "name", "message": "is invalid"}` — `"is invalid"`
  is the fallback for errors that aren't a `[message: ..., var: ...]` keyword list
- Multiple errors are returned together in a single response

## DSL Reference

### Three Syntax Variants

The DSL supports three ways to define routes:

**1. Verb shortcuts (preferred)** — method is the entity name:
```elixir
get :auth do
  run fn conn, _params -> render_inertia(conn, "Auth") end
end

post :login do
  run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "OK") end
  argument :code, :string, allow_nil?: false
end
```

**2. Positional method arg** — method as second positional argument to `route`:
```elixir
route :logout, :post do
  run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "OK") end
end
```

**3. Default method** — `route` without method defaults to `:get`:
```elixir
route :profile do
  run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "Profile") end
end
```

All three produce the same `Route` struct. Verb shortcuts (`get`, `post`, `patch`, `put`, `delete`) use `auto_set_fields: [method: method]` on the Spark entity, while `route` uses `args: [:name, {:optional, :method}]` with `default: :get` on the `method` schema option.

### Full DSL Example

```elixir
typed_controller do
  module_name MyAppWeb.SessionController  # Required: generated controller module
  namespace "auth"                        # Optional: groups routes into namespace file

  get :auth do                            # Verb shortcut (GET)
    run fn conn, _params -> ... end
    description "JSDoc description"       # Optional
    deprecated true                       # Optional: true or "message"
  end

  post :login do                          # Verb shortcut (POST)
    run fn conn, _params -> ... end
    see [:auth, :logout]                  # Optional: JSDoc @see tags
    argument :code, :string, allow_nil?: false
  end

  route :profile do                       # Default method (GET)
    namespace "account"                   # Optional: route-level namespace override
    run fn conn, _params -> ... end
    argument :user_id, :string
  end
end
```

### Route Options

| Option | Type | Required | Default | Description |
|--------|------|----------|---------|-------------|
| `name` | atom | Yes | - | Controller action name (positional arg) |
| `method` | atom | No | `:get` | HTTP method (`:get`, `:post`, `:patch`, `:put`, `:delete`). Implicit with verb shortcuts. |
| `run` | fn/2 or module | Yes | - | Handler function or module implementing `Route` behaviour |
| `description` | string | No | - | JSDoc description for generated TypeScript |
| `deprecated` | bool/string | No | - | Mark route as deprecated |
| `see` | list(atom) | No | `[]` | Related route names for JSDoc `@see` tags |
| `namespace` | string | No | - | Namespace for this route (overrides controller-level namespace) |
| `zod_schema_name` | string | No | - | Override generated Zod schema name (avoids collisions with RPC) |
| `valibot_schema_name` | string | No | - | Override generated Valibot schema name (avoids collisions with RPC) |
| `returns` | Ash type | No | - | JSON response body type → exported `{Route}Result` TS type. Plain data only (no resources, unions or recursive types, at any depth; checked when the manifest compiles, like argument types). Declarative only — the handler still sends the body |
| `constraints` | keyword | No | `[]` | Constraints for `returns`; validated/folded at compile time like argument constraints |

### Argument Options

| Option | Type | Required | Default | Description |
|--------|------|----------|---------|-------------|
| `name` | atom | Yes | - | Argument name (positional arg) |
| `type` | Ash type | Yes | - | Any form `Ash.OptionsHelpers.ash_type/0` accepts — `:string`, a custom type module, or `{:array, inner}`. Array item constraints go under `constraints: [items: [...]]`. Plain data only, like `returns` (no resources, embedded resources, unions or recursive types; checked when the manifest compiles) |
| `constraints` | keyword | No | `[]` | Type constraints. Validated and folded against the type's constraint schema at compile time (invalid constraints are compile errors); folded defaults drive both runtime enforcement and the generated Zod/Valibot schemas. |
| `allow_nil?` | boolean | No | `true` | Whether the argument can be nil. `false` makes it required (unless it has a `default`) and rejects a sent `null`, a default or not. |
| `default` | any | No | - | Value used when the request omits the argument, whatever `allow_nil?` (like a create/update action argument). A literal is cast and constraint-checked at compile time (an invalid one is a compile error); a zero-arity function or `{m, f, a}` is called per request and its result cast and checked (a 500 if it fails). A sent `null` (or `""` that casts to `nil`) stays `nil`. Makes the argument optional in the generated TypeScript. |

### Handler Types

**Inline function**:
```elixir
get :auth do
  run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "Auth") end
end
```

**Handler module** (implements `AshTypescript.TypedController.Route`):
```elixir
post :login do
  run MyApp.LoginHandler
  argument :code, :string, allow_nil?: false
end
```

### Constraints

Typed controllers are validated at compile time with these constraints:

- **Unique route names** — no duplicate names within a module
- **Handlers required** — every route must have a `run` handler
- **Valid argument types** — all argument types must be valid Ash types
- **Valid names for TypeScript** — not a typed-controller verifier: `AshTypescript.Manifest.NameCheck` checks route names (raw name without `?` or `_<digit>`; every generated function, path helper, type and schema name, `zod_schema_name` / `valibot_schema_name` values included, an identifier and not a JS reserved word; the fetch function name only when `Codegen.fetch_function?/2` says it is generated, by the DSL verb (the manifest tracks `typed_controller_mode` with `compile_env`; codegen's `validate_fetch_function_names!/1` raises when the router's verb gives a route a reserved fetch function name); input and result type names not a predefined TS type name like `string`), argument names and `returns` / argument field names when the manifest compiles, with the manifest's formatter (rules in `AshTypescript.NameValidation`)
- **Valid argument/`returns` types** — `FoldArgumentConstraints` rejects types that aren't Ash types (`Ash.Type.ash_type?/1`) with a DslError
- **Valid literal defaults** — `FoldArgumentConstraints` casts a literal `default` and applies the folded constraints; one that fails is a compile error ("The default \"many\" of argument `size` is not a valid :integer: is invalid").
- **Valid argument constraints** — constraints are validated and folded against the type's constraint schema by the `FoldArgumentConstraints` transformer, so invalid constraints are compile errors exactly as in Ash. Folding also makes type defaults explicit (`allow_empty?: false`, `trim?: true` for strings), which is what drives the derived `min(1)` in route Zod/Valibot schemas and the runtime trimming/nulling behavior.

Path parameters are also validated at codegen time:

- Every `:param` in the router path must have a matching DSL argument (missing arguments produce a clear error with suggested fixes; the suggested argument has `allow_nil?: false` when the param is in every mount's path, and types are rendered with `inspect/1`)
- **Always-present path params** must have `allow_nil?: false`
- **Sometimes-present path params** (multi-mount) must have `allow_nil?: true`

See [Path Param `allow_nil?` Validation](#path-param-allow_nil-validation) for details.

## Router Introspection

### How It Works

The `RouterIntrospector` reads `Router.__routes__/0` at codegen time to discover actual URL paths for each controller action. It matches routes by controller module and action name.

The router's verb and path win: a mounted route's info takes the router entry's verb, and every codegen decision (fetch function or not, query string vs body, JSON manifest `method`) reads it. The DSL verb is declared intent. `TypedController.Codegen.route_warnings/2` builds one warning, printed once per codegen run by the Orchestrator to stderr: a line for a route the router mounts with another verb than the DSL (a `route :x` without a method counts as `:get`), a line for a route the router doesn't mount (helpers with an empty path), or a single line when no `router` is configured (or it isn't a Phoenix router). There is no config switch. Route validation errors are thrown as `{:error, msg}` (not raised), so `mix ash_typescript.codegen` reports them as a Mix error without a stacktrace.

### Single Mount

```elixir
# Router
scope "/auth" do
  get "/", SessionController, :auth
  get "/providers/:provider", SessionController, :provider_page
  post "/login", SessionController, :login
end
```

Generated TypeScript uses paths directly — no scope prefix needed.

### Multi-Mount

When the same controller is mounted at multiple paths:

```elixir
scope "/admin", as: :admin do
  get "/auth", SessionController, :auth
end

scope "/app", as: :app do
  get "/auth", SessionController, :auth
end
```

The introspector generates one function per mount with scope prefix:
- `adminAuthPath()` → `"/admin/auth"`
- `appAuthPath()` → `"/app/auth"`

**Disambiguation requirement**: Multi-mount scopes need unique `as:` options, or `as:` on all but one of them (that mount gets the unprefixed names, `loginPath` next to `adminLoginPath`). Only mounts that would get the same names are ambiguous; the introspector throws `{:error, msg}` for them (naming route-level and scope `as:`), which codegen reports as a Mix error. Router entries of one action at the same path that differ only in verb (`resources … only: [:update]` mounts PATCH and PUT, the PUT without a helper) are collapsed to one mount first (`collapse_verbs/2`): the entry with the DSL verb, else the first.

### Path Parameter Extraction

Path parameters (`:provider`, `:id`) are extracted from router paths using regex and become typed function parameters in TypeScript.

## TypeScript Code Generation

### GET Routes → Path Helpers

GET routes generate simple synchronous functions that return path strings:

```typescript
export function authPath(): string {
  return "/auth";
}

export function providerPagePath(path: { provider: string }): string {
  return `/auth/providers/${pathSegment("provider", path.provider)}`;
}
```

A param that is its whole segment, and each element of a glob (`*path`), goes
through the routes file's `pathSegment(name, value)`
(`TypescriptStatic.generate_path_segment_function/0`, emitted when a helper calls
it, in both modes): `encodeURIComponent`, except that it throws for `""`, `"."` and
`".."`, which would change the request path (URL parsing removes dot segments,
`%2E` forms included; Plug drops empty ones). A param after a prefix in its segment
(`v:version`) keeps `encodeURIComponent`. `RouteRenderer.interpolate_path/4` works
per segment to tell them apart. Tests: `route_paths_test.exs`,
`runRouteHelperTests.ts`.

### GET Routes with Arguments → Query Parameters

When GET routes have arguments (excluding path parameters), arguments become typed query parameters using `URLSearchParams`:

```typescript
export function searchPath(query: { q: string; page?: number | null | undefined; tags?: Array<string> | null | undefined }): string {
  const base = "/search";
  const searchParams = new URLSearchParams();
  searchParams.set("q", String(query.q));
  if (query?.page !== undefined && query?.page !== null) searchParams.set("page", String(query.page));
  if (query?.tags !== undefined && query?.tags !== null) { if (query.tags.length === 0) searchParams.set("tags", ""); else query.tags.forEach((v) => searchParams.append("tags[]", String(v))); }
  const qs = searchParams.toString();
  return qs ? `${base}?${qs}` : base;
}
```

- Required arguments (`allow_nil?: false`, no default) → always set on `searchParams`
- Optional arguments → set only when neither `undefined` nor `null`; array arguments append one `name[]` entry per item, and an empty array a bare `name=` (the request handler's `empty_query_arrays/2` reads it as `[]` for an array argument)
- A nilable argument with a `default` has no `| null` in a GET query type: `null` is omitted, and an omitted argument gets the default
- If all arguments are optional, the `query` parameter itself is optional (`query?:`)
- Path parameters are excluded from query args (they stay in the URL template)

### Mutation Routes → Typed Async Functions

POST/PATCH/PUT/DELETE routes generate async functions with typed inputs. In `:full` mode, the file includes a `TypedControllerConfig` interface and `executeTypedControllerRequest` helper function (generated once by `TypescriptStatic`), which all mutation functions delegate to:

```typescript
export type LoginInput = {
  code: string;
  rememberMe?: boolean | null | undefined;
};

export async function login(
  input: LoginInput,
  config?: TypedControllerConfig,
): Promise<Response> {
  return executeTypedControllerRequest(
    "/auth/login", "POST", "login", JSON.stringify(input), config,
  );
}
```

### Routes with Path Parameters + Input

When a mutation route has both path parameters and action arguments:

```typescript
export type UpdateProviderInput = {
  enabled: boolean;
  displayName?: string | null | undefined;
};

export async function updateProvider(
  path: { provider: string },
  input: UpdateProviderInput,
  config?: TypedControllerConfig,
): Promise<Response> {
  return executeTypedControllerRequest(
    `/auth/providers/${pathSegment("provider", path.provider)}`, "PATCH", "updateProvider",
    JSON.stringify(input), config,
  );
}
```

### Result Types (`returns`)

Routes declaring `returns` get `export type {Route}Result = ...` (name from
`Codegen.route_result_type_name/2`, scope-prefixed for multi-mount), rendered for
**every** route, GET included and in `:paths_only` mode. Mutation functions of such
routes return `Promise<TypedControllerResponse<{Route}Result>>` instead of
`Promise<Response>`.

- **GET routes with `returns` get a fetch function** (`search(query, config)`) in
  `:full` mode, via `RouteRenderer.render_get_fetch_function/1`. It takes the path
  helper's params (`path`/positional per `typed_controller_path_params_style`, then
  `query`) plus `config`, and calls the path helper for the URL. Path/query
  serialization and `_basePath` therefore live in one place, and the base path is
  never applied twice. GET routes without `returns` stay path-helper only.
- Under `:args`, a path param whose client name is a JS reserved word (`new`) is
  bound as `<name>Param` (`showItemPath(newParam: string)`), in the parameter, the
  URL interpolation and the GET fetch function's call to the path helper
  (`RouteRenderer.path_param_local/1`). It isn't a name check: the manifest can't
  tell path params from body arguments (path params come from the router at
  codegen), and positional names aren't API. `:object` keeps the key (`path: { new }`).
- `Codegen.fetch_function?/1` is the single rule for "has a fetch function" (full
  mode and mutation, or GET with `returns`). It's used by the renderer,
  `collect_route_exports/1` and both manifests (`functionName` / Function column).
- `executeTypedControllerRequest` sends `Content-Type: application/json` only when
  there is a body.

- Their fetch functions pass `{ Accept: "application/json" }` as the trailing
  `defaultHeaders` argument of `executeTypedControllerRequest`. It's merged after
  `Content-Type` and before `config.headers`, so callers can override it. Routes
  without `returns` omit the argument.
- `TypedControllerResponse<T>` (emitted by `TypescriptStatic` in `:full` mode) is a
  union discriminated on `ok`: `json(): Promise<T>` when `ok: true`, `Promise<unknown>`
  otherwise. A plain `Response` is assignable to it, so no cast is needed.
- **Plain data only, checked when the manifest compiles.**
  `AshTypescript.Manifest.PlainData.check_route!/2`, run from `TypedRoutes.decorate/5`
  right after the untyped-struct check, walks the decorated arguments (in declaration
  order, labelled `argument :name`, verb "accepts") and then `returns` with
  `AshRpc.Introspection.find_type_root/4` (`cycles: :report`) and raises a
  `Spark.Error.DslError` (path `[:typed_controller, route]`; Spark sets `module` to the
  manifest module, the message names the controller and route) for a resource, an
  embedded resource (a `:struct` `instance_of` a resource is a resource node once
  decorated) or a union at any depth, and for a named type that contains itself
  (codegen expands named types inline), with the path in the message (`returns → [] →
  metadata`). It walks NewTypes and custom types declared in the manifest's
  `custom_types`, which the old DSL-time check (removed) couldn't see. Scalars, enums,
  arrays and untyped values stay allowed at the top level. A controller not listed in
  the manifest isn't checked, but it isn't generated or served either.
- **Names are checked when the manifest compiles.** `AshTypescript.Manifest.NameCheck`
  (run by `DecorateManifest`) takes the route's client-name slots (`:route_argument`,
  and `:type_field` / `:union_member` slots of `returns` and every argument type, from
  `TypeUses.positions/1`) and its binding slots (`:route_function` for the fetch
  function, path helper, input type and result type names, `:route_schema` for the
  zod/valibot schema names, built with
  `TypedController.Codegen`'s builders and the manifest's formatter). A failure is
  `Spark.Error.DslError` at path `[:names]`, "Invalid generated names found.", with
  lines such as `- argument :remember_me? → "rememberMe?" (formatted), not an
  identifier: rename it, e.g. :remember_me` under `Route :login of MyApp.Session:`.
  There is deliberately no route-level name mapping: handlers send/receive bodies
  as-is. A type's own `typescript_field_names/0` is honored, as for RPC; an invalid
  *mapped* name is reported against the mapping. A controller not listed in
  `typed_controllers:` isn't checked.
- **Enforcement.** Spark reports verifier failures (`VerifyTypedController`'s
  duplicate-route, handler and argument-type checks) as compile warnings only.
  `Orchestrator.generate/2` re-runs them through `VerifierChecker` for every configured
  typed controller and typed channel (independent of RPC output), so codegen fails.
- **Route-only named types.** Named types referenced only by routes are generator
  `always:` roots, so they're in the manifest type lookup and decorated like RPC types.
  `AshTypescript.TypeSystem.Introspection.named_type_definition/1` (used by `TypeMapper`,
  `SchemaCore`) reads them from there and raises for a type missing from the manifest.
- The type comes from `TypeMapper.map_route_result_type/1`: plain wire types (no
  `__type`/`__primitiveFields` field-selection metadata). It recurses through arrays
  and typed maps/structs of the decorated `%Ash.Info.Manifest.Type{}`, using their
  decorated client names (`typescript_field_names` overrides included). Containers
  without `fields` map to `AshTypescript.untyped_map_type()`. A declared custom
  type references its alias (`Money`, from `Codegen.CustomTypeAliases`); other
  NewType/enum `:type_ref`s are expanded through `named_type_definition/1` (the
  manifest type lookup). Enums become inline literal unions, so result types
  depend on types in `ash_types.ts` only for scalar and custom-type aliases.
- `returns` doesn't enforce anything: `RequestHandler` never checks the handler's
  response. Handlers opt in to matching output via `AshTypescript.TypedController.json/2`.
- `FoldArgumentConstraints` runs `Ash.Type.init/2` after validation, for arguments and
  `returns`, as Ash does for action arguments. This merges a NewType's own constraints
  (its `fields`) and resolves nested field types (`:uuid` → `Ash.Type.UUID`). Without it,
  casting silently skips nested values of NewType arguments.
- `AshRpc.ValueFormatter`'s `:type_ref` dispatch falls back to
  `TypeResolver.resolve_definition/1` for named types missing from the manifest (types
  used only by typed controllers).
- Result types are listed in namespace re-exports (`:type`), the JSON manifest
  (`types.result`) and the Markdown manifest (`Result Type` column).

### Function Parameter Order

1. **Path object** (if route has path parameters): `path: { param: string }`
2. **Input** (if route has arguments): `input: TypeInput`
3. **Config** (always optional): `config?: TypedControllerConfig`

### Input Type Generation

- Types are derived from route arguments (colocated in the DSL)
- Field names are mapped through the output field formatter (e.g. `display_name` → `displayName`)
- Optional fields: arguments with `allow_nil?: true` (default) or with a default value
- Required fields: arguments with `allow_nil?: false` and no default
- Nilable arguments render as `field?: T | null` (both optional and nullable)

### Function Naming

| Scenario | Path helper (all routes) | Fetch function (mutations, GET with `returns`) |
|----------|-----|---------|
| Single mount | `actionNamePath` | `actionName` |
| Multi-mount | `scopePrefixActionNamePath` | `scopePrefixActionName` |

## Controller Namespaces

Typed controllers support namespaces for organizing generated route helpers into separate files (same concept as RPC namespaces).

### Namespace Levels

| Level | Syntax | Scope |
|-------|--------|-------|
| Controller-level | `namespace "auth"` inside `typed_controller do` | Default for all routes in controller |
| Route-level | `namespace "account"` inside route `do` block | Override for specific route |

### Namespace Precedence

Route-level namespace overrides controller-level namespace. If no namespace is set at either level, routes go into the main routes file.

### Generated Output

Namespace file generation requires `enable_controller_namespace_files: true`. With
`namespace "auth"` on the controller:

- `generated_routes.ts` (the `routes_output_file`) — the main routes file; contains all
  route implementations. It does **not** import the namespace files.
- `auth.ts`, written to `controller_namespace_output_dir` (default: the routes file's own
  directory) — a namespace file that **re-exports** the namespaced routes *from* the main
  routes file (`export { login, loginPath, ... } from "./generated_routes";`).

Route exports are categorized as:
- `:value` — path helper functions
- `:type` — input type definitions
- `:zod_value` — Zod schema constants
- `:valibot_value` — Valibot schema constants

Path helpers are exported for every route; the fetch function per
`Codegen.fetch_function?/1`; the named input type only for mutation routes in
`:full` mode; the result type for every route declaring `returns`; the `:zod_value`/`:valibot_value`
schemas for every route with non-path arguments (matching what
`RouteRenderer` actually renders). The same predicate drives both manifests.

### Implementation

- `RouteConfigCollector.resolve_route_namespace/2` — resolves namespace precedence
- `Codegen.get_routes_by_namespace/1` — groups routes by resolved namespace
- `Codegen.collect_route_exports/1` — categorizes exports for re-export generation
- `ImportResolver.generate_namespace_reexport_content/5` — shared namespace file generator (used by both RPC and controller codegen)

## Base Path

When `typed_controller_base_path` is configured (string or `{:runtime_expr, "..."}`), all generated route URLs are prefixed with a `_basePath` variable.

### How It Works

1. **Config** (`lib/ash_typescript.ex`): `typed_controller_base_path/0` returns `""` by default
2. **Codegen** (`codegen.ex`): reads the config, passes `base_path` to both `TypescriptStatic` and `RouteRenderer`
3. **TypescriptStatic** (`typescript_static.ex`): `generate_base_path_variable/1` emits `const _basePath = ...;` when non-empty (uses `AshTypescript.Helpers.format_ts_value/1` for string vs runtime_expr formatting)
4. **RouteRenderer** (`route_renderer.ex`): `build_url_template/4` and `build_url_template_to_variable/4` accept `has_base_path` flag — when true, URLs are prefixed with `${_basePath}`

In `:paths_only` mode, the `_basePath` variable is generated standalone (not inside `generate_static_code`) since the static code block is skipped.

### Format Function

`AshTypescript.Helpers.format_ts_value/1` is the shared utility for embedding config values in TypeScript:
- String → `"\"value\""`
- `{:runtime_expr, expr}` → `expr` (raw JS)

RPC endpoint formatting (`AshTypescript.Rpc.Codegen.format_endpoint_for_typescript/1`) formats the same way.

### Test File

`test/ash_typescript/typed_controller/base_path_test.exs` — covers default (no prefix), static string, runtime expression, option passthrough, and paths_only mode.

## Paths-Only Mode

When `typed_controller_mode: :paths_only` is configured, only path helper functions are generated for all routes (including mutation routes). No input types or async fetch functions are produced; result types (routes with `returns`) and route schemas still are.

```elixir
config :ash_typescript,
  typed_controller_mode: :paths_only
```

This is useful when mutations are handled via a different client library or directly with `fetch`. In `:full` mode (the default), mutation routes generate both a path helper and a typed async fetch function.

**Implementation**: `RouteRenderer.render_no_zod/2` renders a fetch function only when `Codegen.fetch_function?/1` holds (`:full` mode and a mutation route or a GET route with `returns`); otherwise only the path helper (and any result type) is rendered.

## TypescriptStatic Code Generation

The `TypescriptStatic` module generates boilerplate TypeScript code included once at the top of the routes file:

1. **Import statements** — no Zod import (route schemas live in `ash_zod.ts`). The custom imports are built by `TypescriptStatic.generate_imports/1` and emitted in both `:full` and `:paths_only` mode: `import_into_generated` and `typed_controller_import_into_generated`, deduplicated by `import_name` (the typed-controller entry wins). The rest of this list is `:full` only
2. **Hook context type** — `TypedControllerHookContext` type alias (if hooks are enabled)
3. **`TypedControllerConfig` interface** — Configuration object for requests (headers, fetchOptions, customFetch, hookCtx)
4. **`executeTypedControllerRequest` helper** — Centralizes request execution with hook integration (before/after hooks, custom fetch, header merging)

All mutation action functions generated by `RouteRenderer` delegate to `executeTypedControllerRequest` rather than calling `fetch` directly. This ensures consistent behavior across all routes and a single point for hook integration.

**Implementation**: `lib/ash_typescript/typed_controller/codegen/typescript_static.ex`

## Lifecycle Hooks

Typed controller hooks follow the same pattern as RPC hooks but are scoped to typed controller requests.

**Config keys:**
- `typed_controller_before_request_hook` — called before each request, can modify `TypedControllerConfig`
- `typed_controller_after_request_hook` — called after each request, receives response
- `typed_controller_hook_context_type` — TypeScript type for the `hookCtx` field
- `typed_controller_import_into_generated` — imports for hook modules

**Hook signatures:**
```typescript
// beforeRequest: can modify config (add headers, credentials, timing, etc.)
async function beforeRequest(actionName: string, config: TypedControllerConfig): Promise<TypedControllerConfig>

// afterRequest: observe response (logging, timing, telemetry)
async function afterRequest(actionName: string, response: Response, config: TypedControllerConfig): Promise<void>
```

When hooks are enabled, `TypedControllerConfig` gains a `hookCtx?: TypedControllerHookContext` field for per-request metadata.

**Implementation**: `TypescriptStatic.generate_helper_function/0` injects hook calls into `executeTypedControllerRequest`.

## Validation Schema Generation (Zod & Valibot)

When `generate_zod_schemas: true`, routes with non-path arguments generate Zod
schemas — **any** route, not just mutations: a GET route's query arguments are
exactly what its path helper takes, so they get a schema too. These are emitted into the **shared Zod file** (`zod_output_file`, e.g.
`ash_zod.ts`) — not into the routes file — via `Codegen.collect_route_zod_schemas/1`,
which passes them to the shared schema generator as `additional_schemas`:

```typescript
export const loginZodSchema = z.object({
  code: z.string().min(1),
  rememberMe: z.boolean().nullable().optional(),
});
```

When `generate_valibot_schemas: true`, the same routes also generate Valibot
schemas into the shared Valibot file (`valibot_output_file`, e.g. `ash_valibot.ts`)
via `Codegen.collect_route_valibot_schemas/1`:

```typescript
export const loginValibotSchema = v.object({
  code: v.pipe(v.string(), v.minLength(1)),
  rememberMe: v.optional(v.nullable(v.boolean())),
});
```

Schema naming follows the `zod_schema_suffix` / `valibot_schema_suffix` configs, or the route's `zod_schema_name` / `valibot_schema_name` overrides. Multi-mount routes include the scope prefix in the schema name.

**Implementation**: `RouteRenderer.render_zod_schema/1` and `render_valibot_schema/1` share `render_validation_schema/3`, which composes each field through the shared `SchemaCore.compose_input_field/5` — the same pipeline RPC action inputs use — so route and action schemas cannot drift. The `min(1)` on `code` is *derived* from the folded `allow_empty?: false` string default, not hardcoded.

## Path Param `allow_nil?` Validation

At codegen time, `Codegen.validate_path_param_allow_nil!/1` validates consistency between route arguments and path parameters across all mounts:

- **Always-present params** (path param at every mount) → must have `allow_nil?: false`
- **Sometimes-present params** (path param at some mounts only) → must have `allow_nil?: true`

This catches configuration errors early rather than producing runtime nil-related bugs.

**Implementation**: `lib/ash_typescript/typed_controller/codegen.ex` — `validate_always_present_allow_nil!/2` and `validate_sometimes_present_allow_nil!/2`.

## Error Handler

The request handler supports configurable error transformation via `typed_controller_error_handler`:

- **MFA tuple** `{Module, :function, extra_args}` — calls `apply(Module, function, [error, context | extra_args])` for each error
- **Module** — calls `Module.handle_error(error, context)` for each error
- **nil** (default) — no transformation

Context map: `%{route: route_name, source_module: source_module}`

Returning `nil` from the handler suppresses that error from the response.

`typed_controller_show_raised_errors` controls whether exceptions show the real message (`true`) or a generic one (`false`, default): "Internal server error" in a 500, the reason phrase in a 4xx, "is invalid" for a failed cast.

**Implementation**: `RequestHandler.maybe_apply_error_handler/2`

## Configuration

### Application Config

Controllers are listed on the manifest module, not in config:

```elixir
use AshTypescript.Manifest, otp_app: :my_app, typed_controllers: [MyApp.Session]
```

```elixir
config :ash_typescript,
  router: MyAppWeb.Router,                  # Phoenix router for path introspection
  routes_output_file: "assets/js/routes.ts", # Output file for route helpers
  typed_controller_mode: :full,             # :full (default) or :paths_only
  typed_controller_path_params_style: :object, # :object (default) or :args
  typed_controller_base_path: "",            # Base URL prefix (string or {:runtime_expr, "..."})

  # Namespace files
  enable_controller_namespace_files: false,  # Split namespaced routes into re-export files
  controller_namespace_output_dir: nil,      # Defaults to the routes file's directory

  # Lifecycle hooks
  typed_controller_before_request_hook: "RouteHooks.beforeRequest",
  typed_controller_after_request_hook: "RouteHooks.afterRequest",
  typed_controller_hook_context_type: "RouteHooks.RouteHookContext",
  typed_controller_import_into_generated: [
    %{import_name: "RouteHooks", file: "assets/js/routeHooks.ts"}
  ],

  # Error handling
  typed_controller_error_handler: {MyApp.ErrorHandler, :handle, []},
  typed_controller_show_raised_errors: false
```

The manifest module's `typed_controllers:` lists all modules using `AshTypescript.TypedController`. `router` is used for path introspection, and `routes_output_file` auto-derives as `ash_routes.ts` in the `output_file` directory.

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `router` | `module` | `nil` | Phoenix router for path introspection |
| `routes_output_file` | `string` | Auto-derived `ash_routes.ts` | Output file path for route helpers |
| `typed_controller_mode` | `:full \| :paths_only` | `:full` | `:full` generates path helpers + fetch functions; `:paths_only` no fetch functions or input types (result types and schemas stay) |
| `typed_controller_path_params_style` | `:object \| :args` | `:object` | Path parameter style in generated TypeScript |
| `typed_controller_base_path` | `string \| {:runtime_expr, string}` | `""` | Base URL prefix for all generated route URLs |
| `enable_controller_namespace_files` | `boolean` | `false` | Split namespaced routes into separate re-export files |
| `controller_namespace_output_dir` | `string \| nil` | `nil` | Directory for controller namespace files (defaults to the routes file's directory) |
| `typed_controller_before_request_hook` | `string \| nil` | `nil` | Function called before typed controller requests |
| `typed_controller_after_request_hook` | `string \| nil` | `nil` | Function called after typed controller requests |
| `typed_controller_hook_context_type` | `string` | `"Record<string, any>"` | TypeScript type for hook context |
| `typed_controller_import_into_generated` | `list(map)` | `[]` | Custom imports (`%{import_name: _, file: _}`) |
| `typed_controller_error_handler` | `mfa \| module \| nil` | `nil` | Custom error transformation handler |
| `typed_controller_show_raised_errors` | `boolean` | `false` | Send the messages of exceptions. For development only |

### Mix Task Integration

Route generation is integrated into the existing `mix ash_typescript.codegen` task:

```bash
mix ash_typescript.codegen              # Generate both RPC types and route helpers
mix ash_typescript.codegen --check      # Verify both are up-to-date (CI)
mix ash_typescript.codegen --dry-run    # Preview changes
```

The `Orchestrator` coordinates all file generation (types, Zod, Valibot, RPC, routes, namespace re-exports) in a single pass. Both `--check` and `--dry-run` flags apply to all generated files.

## Key Files

| File | Purpose |
|------|---------|
| `lib/ash_typescript/typed_controller.ex` | Main DSL module (`use Spark.Dsl`) |
| `lib/ash_typescript/typed_controller/dsl.ex` | DSL extension definition (Route, RouteArgument structs, Spark entities) |
| `lib/ash_typescript/typed_controller/info.ex` | Spark introspection helpers |
| `lib/ash_typescript/typed_controller/route.ex` | Route handler behaviour |
| `lib/ash_typescript/typed_controller/request_handler.ex` | Phoenix→handler request bridge |
| `lib/ash_typescript/typed_controller/transformers/fold_argument_constraints.ex` | Compile-time validation + folding of route-argument and `returns` constraints |
| `lib/ash_typescript/manifest/plain_data.ex` | The plain-data rule for route and publication `returns`, at manifest compile |
| `lib/ash_typescript/typed_controller/transformers/generate_controller.ex` | Compile-time controller module generation |
| `lib/ash_typescript/typed_controller/verifiers/verify_typed_controller.ex` | Compile-time validation |
| `lib/ash_typescript/typed_controller/codegen.ex` | Codegen orchestration entry point (namespace grouping, export collection) |
| `lib/ash_typescript/typed_controller/codegen/route_config_collector.ex` | Route set from the manifest (`manifest_routes_config/1`), resolves namespace precedence |
| `lib/ash_typescript/manifest/route.ex`, `lib/ash_typescript/manifest/route_argument.ex` | `%Route{}` / `%RouteArgument{}` stored in the manifest |
| `lib/ash_typescript/manifest/typed_route_collector.ex` | Reads DSL routes into undecorated structs while the manifest builds |
| `lib/ash_typescript/manifest/typed_routes.ex` | Decorates stored routes and publications (client names, reverse maps, types) |
| `lib/ash_typescript/typed_controller/codegen/router_introspector.ex` | Phoenix router path matching and multi-mount handling |
| `lib/ash_typescript/typed_controller/codegen/route_renderer.ex` | TypeScript function/type/Zod/Valibot schema generation |
| `lib/ash_typescript/typed_controller/codegen/typescript_static.ex` | Static TS code: TypedControllerConfig, executeTypedControllerRequest, imports, hooks |
| `lib/mix/tasks/ash_typescript.codegen.ex` | Mix task integration |
| `lib/ash_typescript.ex` | Config accessors for all typed controller options |

## Testing

### Test Files

| File | Purpose |
|------|---------|
| `test/ash_typescript/typed_controller/codegen_test.exs` | Codegen output validation |
| `test/ash_typescript/typed_controller/base_path_test.exs` | Base path URL prefixing (static, runtime_expr, paths_only) |
| `test/ash_typescript/typed_controller/namespace_test.exs` | Controller namespace grouping and re-exports |
| `test/ash_typescript/typed_controller/request_handler_test.exs` | Argument extraction, casting, validation, dispatch |
| `test/ash_typescript/typed_controller/router_introspection_test.exs` | Router matching and multi-mount |
| `test/ash_typescript/typed_controller/verify_typed_controller_test.exs` | Compile-time verification |
| `test/ash_typescript/manifest/routes_test.exs` | Stored `%Route{}` data, client names, collisions |
| `test/ash_typescript/manifest/plain_data_test.exs` | Plain-data arguments and `returns` (resources, unions, recursion, through NewTypes and declared custom types) |
| `test/ash_typescript/manifest/access_invariant_test.exs` | Routes and publications leave RPC entrypoints and gates unchanged |
| `test/support/inline_manifest.ex` | `InlineManifest.build!/1`: scoped manifests with other typed module lists |
| `test/support/resources/session.ex` | Test typed controller module |
| `test/support/routes_test_router.ex` | Test Phoenix router (single mount) |

### Test Fixtures

- **Single-mount router** (`ControllerResourceTestRouter`): Standard route matching
- **Multi-mount router** (`ControllerResourceMultiMountRouter`): Scope prefix generation with `as:` options
- **Ambiguous router** (`ControllerResourceAmbiguousRouter`): Error case — multi-mount without `as:` disambiguation
- **Single-`as:` router** (`ControllerResourceSingleAsRouter`): multi-mount with `as:` on one mount only (the other gets unprefixed names)
- **Mismatch router** (`ControllerResourceMismatchRouter`): a route mounted with another verb than the DSL declares (route warnings)
- **Allow nil always-present router** (`AllowNilAlwaysPresentErrorRouter`): Error case — path param always present but `allow_nil?: true`
- **Allow nil sometimes-present router** (`AllowNilSometimesPresentErrorRouter`): Error case — path param sometimes present but `allow_nil?: false`

### Running Tests

```bash
mix test test/ash_typescript/typed_controller/   # Typed controller tests
mix test.codegen                                  # Regenerate all TypeScript
cd test/ts && npm run compileGenerated            # Verify TS compilation
```

## Common Issues

| Error | Cause | Solution |
|-------|-------|----------|
| Path is `""` and codegen warns ("No router is configured" / "is not mounted by") | Router not configured, or action not in the router | Configure `router:` in config and add routes to the Phoenix router |
| Multi-mount ambiguity error | A route mounted at several paths with the same helper name | Add `as:` to the route or its scope (unique per mount), or leave it off one scope |
| "Typed controller routes generate the same TypeScript names" (codegen) | Routes of different controllers share a name (`TypedController.Codegen.validate_unique_route_names!/1`, over `collect_route_exports/1`) | Rename one of the routes |
| 500 error from controller | Handler doesn't return `%Plug.Conn{}` | Ensure handler returns `%Plug.Conn{}` directly |
| 500 "is not in the AshTypescript manifest", routes missing from codegen, or codegen warning "not listed in the manifest" | Controller not in the manifest module's `typed_controllers:` | Add it: `use AshTypescript.Manifest, ..., typed_controllers: [MyApp.Session]` |
| Path param without matching argument | Router path has `:param` but no DSL argument | Add `argument :param, :string` to the route definition (with `allow_nil?: false` when it is in the path at every mount) |
| "Invalid generated names found." (manifest compile) naming a route | A route name with `_1` or `?`, a generated name that isn't an identifier, a reserved fetch function name (`:delete`), or an argument or `returns` field name that isn't an identifier once formatted | Do what the line says: rename the route, argument or field, or change `zod_schema_name` / `valibot_schema_name` |
| `allow_nil?: true` on always-present path param | Path param always provided by router | Set `allow_nil?: false` on the argument |
| `allow_nil?: false` on sometimes-present path param | Path param only at some mounts | Set `allow_nil?: true` (default) on the argument |
| Error handler not called | `typed_controller_error_handler` not configured | Add MFA tuple or module to config |
| Hook not executing | Missing import or wrong function name | Check `typed_controller_import_into_generated` and hook function names |
| Generic "Internal server error" in dev | `show_raised_errors` is false | Set `typed_controller_show_raised_errors: true` in dev config |
