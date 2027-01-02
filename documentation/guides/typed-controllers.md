<!--
SPDX-FileCopyrightText: 2025 Torkild G. Kjevik
SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>

SPDX-License-Identifier: MIT
-->

# Typed Controllers

Typed controllers are a simple abstraction that generates ordinary Phoenix controllers from a declarative DSL. The same DSL also enables generating TypeScript path helpers and typed fetch functions, giving you end-to-end type safety for controller-style routes.

## When to Use Typed Controllers

Typed controllers are especially useful for server-rendered pages or endpoints, for example with regards to cookie session management, and anything
else where an rpc action isn't a natural fit.

## Quick Start

### 1. Define a Typed Controller

Create a module that uses `AshTypescript.TypedController` and define your routes. The preferred syntax uses HTTP verb shortcuts (`get`, `post`, `patch`, `put`, `delete`):

```elixir
defmodule MyApp.Session do
  use AshTypescript.TypedController

  # `use AshTypescript.TypedController` imports nothing from Plug/Phoenix —
  # import what your handlers need (or fully qualify the calls)
  import Plug.Conn
  import Phoenix.Controller

  typed_controller do
    module_name MyAppWeb.SessionController

    get :auth do
      run fn conn, _params ->
        render(conn, "auth.html")
      end
    end

    post :login do
      argument :magic_link_token, :string, allow_nil?: false
      argument :remember_me, :boolean
      run fn conn, %{magic_link_token: token, remember_me: remember_me} ->
        case MyApp.Auth.get_user_from_magic_link_token(token) do
          {:ok, user} ->
            conn
            |> put_session(:user_id, user.id)
            |> redirect(to: "/dashboard")

          {:error, _} ->
            conn
            |> put_flash(:error, "Invalid token")
            |> redirect(to: "/auth")
        end
      end
    end

    get :logout do
      run fn conn, _params ->
        conn
        |> clear_session()
        |> redirect(to: "/auth")
      end
    end
  end
end
```

### 2. Add Routes to Your Phoenix Router

The `module_name` in the DSL determines the generated Phoenix controller module. Wire it into your router like any other controller:

```elixir
defmodule MyAppWeb.Router do
  use Phoenix.Router

  scope "/auth", MyAppWeb do
    pipe_through [:browser]

    get "/", SessionController, :auth
    post "/login", SessionController, :login
    get "/logout", SessionController, :logout
  end
end
```

### 3. Configure Code Generation

List the typed controller on your manifest module:

```elixir
defmodule MyApp.AshTypescriptManifest do
  use AshTypescript.Manifest,
    otp_app: :my_app,
    typed_controllers: [MyApp.Session]
end
```

Then set the router and output file in `config/config.exs`:

```elixir
config :ash_typescript,
  router: MyAppWeb.Router,
  routes_output_file: "assets/js/routes.ts"
```

The manifest stores the routes of every listed controller, and both codegen and the request handler read them from there. Codegen skips a controller that isn't listed and warns about it (`warn_on_unlisted_typed_modules`), and at runtime it answers every request with a 500. The manifest depends on the listed controllers at compile time, so a typed controller must not read the manifest at compile time. See [Configuration — Typed controllers and typed channels](../reference/configuration.md#typed-controllers-and-typed-channels).

### 4. Generate TypeScript

Run the code generator:

```bash
mix ash.codegen
# or
mix ash_typescript.codegen
```

This generates a TypeScript file with path helpers and typed fetch functions:

```typescript
// assets/js/routes.ts (auto-generated)

/**
 * Configuration options for typed controller requests
 */
export interface TypedControllerConfig {
  headers?: Record<string, string>;
  fetchOptions?: RequestInit;
  customFetch?: (
    input: RequestInfo | URL,
    init?: RequestInit,
  ) => Promise<Response>;
}

export async function executeTypedControllerRequest(
  url: string,
  method: string,
  actionName: string,
  body: string | undefined,
  config?: TypedControllerConfig,
  defaultHeaders?: Record<string, string>,
): Promise<Response> {
  const processedConfig = config || {};
  const headers: Record<string, string> = {
    ...(body !== undefined ? { "Content-Type": "application/json" } : {}),
    ...defaultHeaders,
    ...processedConfig.headers,
  };
  const fetchFunction = processedConfig.customFetch || fetch;
  const fetchInit: RequestInit = {
    ...processedConfig.fetchOptions,
    method,
    headers,
    ...(body !== undefined ? { body } : {}),
  };
  const response = await fetchFunction(url, fetchInit);
  return response;
}

export function authPath(): string {
  return "/auth";
}

export function loginPath(): string {
  return "/auth/login";
}

export type LoginInput = {
  magicLinkToken: string;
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

export function logoutPath(): string {
  return "/auth/logout";
}
```

### 5. Use in Your Frontend

```typescript
import { authPath, login, logoutPath } from "./routes";

// Every route generates a path helper
const authUrl = authPath(); // "/auth"

// POST/PATCH/PUT/DELETE routes also generate typed async functions
const response = await login(
  { magicLinkToken: "my-token", rememberMe: true },
  { headers: { "X-CSRF-Token": csrfToken } },
);

const logoutUrl = logoutPath(); // "/auth/logout"
```

## DSL Reference

### `typed_controller` Section

| Option | Type | Required | Description |
|--------|------|----------|-------------|
| `module_name` | atom | Yes | The Phoenix controller module to generate (e.g., `MyAppWeb.SessionController`) |
| `namespace` | string | No | Default namespace for all routes in this controller. Can be overridden per-route. |

### Three Route Syntaxes

The DSL supports three ways to define routes:

**Verb shortcuts (preferred)** — the HTTP method is the entity name:
```elixir
get :auth do
  run fn conn, _params -> render(conn, "auth.html") end
end

post :login do
  run fn conn, _params -> handle_login(conn) end
  argument :code, :string, allow_nil?: false
end
```

**Positional method arg** — method as second argument to `route`:
```elixir
route :logout, :post do
  run fn conn, _params -> handle_logout(conn) end
end
```

**Default method** — `route` without method defaults to `:get`:
```elixir
route :home do
  run fn conn, _params -> render(conn, "home.html") end
end
```

### Route Options

| Option | Type | Required | Default | Description |
|--------|------|----------|---------|-------------|
| name | atom | Yes | — | Controller action name (positional arg) |
| `method` | atom | No | `:get` | HTTP method: `:get`, `:post`, `:patch`, `:put`, `:delete`. Implicit with verb shortcuts. For a mounted route the generated code follows the router's verb; codegen warns when it differs from this one (a `route :x` without a method counts as `:get`) |
| `run` | fn/2 or module | Yes | — | Handler function or module |
| `description` | string | No | — | JSDoc description in generated TypeScript |
| `deprecated` | boolean or string | No | — | Mark as deprecated in TypeScript (`true` for default message, string for custom) |
| `see` | list of atoms | No | `[]` | Related route names for JSDoc `@see` tags |
| `namespace` | string | No | — | Namespace for this route (overrides controller-level namespace) |
| `zod_schema_name` | string | No | — | Override generated Zod schema name (avoids collisions with RPC) |
| `valibot_schema_name` | string | No | — | Override generated Valibot schema name (avoids collisions with RPC) |
| `returns` | Ash type | No | — | Type of the JSON response body, used to generate a TypeScript result type. Plain data types only. See [Response Types](#response-types) |
| `constraints` | keyword | No | `[]` | Constraints for the `returns` type (e.g. `fields` for a `:map`). Validated against `Ash.Type.constraints/1` at compile time |

### `argument` Options

| Option | Type | Required | Default | Description |
|--------|------|----------|---------|-------------|
| name | atom | Yes | — | Argument name (positional arg) |
| type | Ash type | Yes | — | An Ash type that is plain data: `:string`, `:boolean`, `:integer`, an enum, a typed map (`:map` with `fields`, an `Ash.TypedStruct`, a NewType of one), a custom type module, or `{:array, inner}` of those. Resources, embedded resources, unions and recursive types are rejected (see [Response Types](#response-types)). On GET routes and in path params, only scalars (and, in a GET query string, arrays of scalars) are allowed; see [Compile-Time Validation](#compile-time-validation) |
| `constraints` | keyword | No | `[]` | Type constraints (e.g. `min_length`, `match`, `min`, `max`). Validated against `Ash.Type.constraints/1` at compile time — invalid constraints are compile errors — and enforced at runtime like Ash action arguments |
| `allow_nil?` | boolean | No | `true` | If `false`, argument is required (unless it has a `default`) and can't be `null`, a default or not |
| `default` | any | No | — | Value the handler receives when the request omits the argument, whatever `allow_nil?`, like a create/update action argument. A literal is cast and constraint-checked at compile time (`default: "25"` on an `:integer` is `25`; an invalid one is a compile error, and so is one that casts to `nil`, like `default: ""` on a string, when `allow_nil?` is `false`); a zero-arity function or `{m, f, a}` is called on each request and its result cast and checked (a result that fails is a 500, logged). A sent `null` (or `""` that casts to `nil`) stays `nil`: a 422 when `allow_nil?` is `false`; an argument with a default is optional in the generated TypeScript |

## Route Handlers

### Inline Functions

The simplest approach — define the handler directly in the DSL:

```elixir
get :auth do
  run fn conn, _params ->
    render(conn, "auth.html")
  end
end
```

### Handler Modules

For more complex logic, implement the `AshTypescript.TypedController.Route` behaviour:

```elixir
defmodule MyApp.Handlers.Login do
  @behaviour AshTypescript.TypedController.Route

  @impl true
  def run(conn, %{magic_link_token: token}) do
    case MyApp.Auth.get_user_from_magic_link_token(token) do
      {:ok, user} ->
        conn
        |> Plug.Conn.put_session(:user_id, user.id)
        |> Phoenix.Controller.redirect(to: "/dashboard")

      {:error, _} ->
        conn
        |> Phoenix.Controller.put_flash(:error, "Invalid token")
        |> Phoenix.Controller.redirect(to: "/auth")
    end
  end
end
```

Then reference it in the DSL:

```elixir
post :login do
  argument :magic_link_token, :string, allow_nil?: false
  run MyApp.Handlers.Login
end
```

Handlers **must** return a `%Plug.Conn{}` struct. Returning anything else results in a 500 error.

## Request Handling

When a request hits a typed controller route, AshTypescript automatically:

1. **Resolves** param keys to argument names, per source. Query and body keys must be an argument's generated client name (from your `output_field_formatter`); router path params resolve by their segment name (`:user_id`). Keys matching no argument (another casing, an undeclared name, a segment name sent outside the path) are dropped. An argument reached by more than one key or source is rejected with an `ambiguous_param` 422
2. **Strips** Phoenix internal params (`_format`, `action`, `controller`, params starting with `_`). An argument named by one of them (its client name, or its raw name, which path segments use) would never be received, so it fails the manifest compile ("has arguments the request handler never receives")
3. **Extracts** only declared arguments (undeclared params are dropped)
4. **Validates** required arguments (`allow_nil?: false` and no `default`) — missing args produce 422 errors; an omitted argument with a `default` gets the default, while a sent `null` stays `nil` (a 422 on a non-nilable argument)
5. **Formats and casts** values. Nested keys are converted per the argument's type, as for RPC action inputs: nested keys must be the client names of their type (`typescript_field_names` mappings included; any other key is an `unknown_input` 422 whose `path` locates it), and untyped maps are passed through as sent. Values are then cast with `Ash.Type.cast_input/3`, and invalid values produce 422 errors. When a type returns an exception as its error, the 422 says `"is invalid"`, without the exception's message unless `typed_controller_show_raised_errors` is on
6. **Applies constraints** using `Ash.Type.apply_constraints/3` — violations (e.g. `min_length`, `match`, `min`/`max`) produce 422 errors. This follows Ash string semantics: strings are trimmed by default (`trim?: true`), and `""` on a nilable string is normalized to `nil` (on an `allow_nil?: false` string, default or not, it produces a 422 "is required")
7. **Dispatches** to the handler with atom-keyed params

Errors from every argument are collected and returned in one 422; the handler is not called. The route's arguments, client names and formatter come from the manifest, so the controller must be listed in the manifest module's `typed_controllers:` option; otherwise every request returns a 500 (with `typed_controller_show_raised_errors` enabled, its message says the controller is not in the manifest). The `output_field_formatter` used here is the one baked into your AshTypescript manifest at compile time (the same one the RPC runtime uses); changing it at runtime has no effect. See [Configuration — Manifest Module](../reference/configuration.md#manifest-module-required).

### Error Responses

Route errors use the same shape as RPC errors — the `AshRpcError` type described
in [Error Handling](error-handling.md) — so one client-side handler works for
both. All keys are run through the configured `output_field_formatter`.

**422 Unprocessable Entity** (validation errors):

```json
{
  "errors": [
    {
      "type": "required",
      "message": "is required",
      "shortMessage": "Required field",
      "vars": { "field": "code" },
      "fields": ["code"],
      "path": []
    },
    {
      "type": "invalid_argument",
      "message": "length must be greater than or equal to %{min}",
      "shortMessage": "Invalid argument",
      "vars": { "field": "username", "min": 3 },
      "fields": ["username"],
      "path": []
    }
  ]
}
```

All validation errors are collected in a single pass, so the client receives
every issue at once. An argument that violates several constraints produces one
error per violation. Errors name an argument by its client name (`fields:
["userId"]` under `:camel_case`), and a nested `unknown_input` error's `path`
starts with it.

As with RPC errors, `message` keeps its `%{var}` placeholders and `vars` carries
the values — interpolation is left to the client, so you can localize or reword
messages. See [Message Interpolation](error-handling.md#message-interpolation).

**500 Internal Server Error** (handler doesn't return `%Plug.Conn{}`, the
handler raised, or the controller isn't listed in the manifest module's
`typed_controllers:` option). Once the response is sent, the exception is
reraised, so Phoenix and your error reporting (`Plug.ErrorHandler`,
`Sentry.PlugCapture`) see it. AshTypescript doesn't log it itself. In tests,
use `assert_error_sent 500, fn -> ... end`. With
`typed_controller_show_raised_errors: true` (otherwise `message` is
`"Internal server error"`):

```json
{
  "errors": [
    {
      "type": "internal_error",
      "message": "MyApp.Session route :login: Route handler must return %Plug.Conn{}, got: {:ok, \"result\"}",
      "shortMessage": "Internal error",
      "vars": {},
      "fields": [],
      "path": []
    }
  ]
}
```

An exception whose `Plug.Exception.status/1` is below 500 (one with a
`plug_status: 404` field, like `Ecto.NoResultsError`) answers that status
instead, with a `type` named after the status (`"not_found"`). It is logged at
debug level and not reraised. Like a 500, its `message` is the exception's message only with
`typed_controller_show_raised_errors: true`, since that message can carry
internals (an `Ecto.NoResultsError` holds its query). Otherwise `message` is
the status's reason phrase (`"Not Found"`). To send a specific message with a
4xx, have the handler send the response itself rather than raise.

## Generated TypeScript

### Path Helpers

Every route, whatever its method, generates a synchronous path helper (`<name>Path`). Mutation routes, and GET routes with `returns`, also get a fetch function (see below); in `:paths_only` mode no route gets a fetch function or an input type, but routes with `returns` keep their result type and the route schemas are still generated.

```elixir
get :auth do
  run fn conn, _params -> render(conn, "auth.html") end
end
```

```typescript
export function authPath(): string {
  return "/auth";
}
```

### GET Routes with Arguments — Query Parameters

Arguments on GET routes become query parameters:

```elixir
get :search do
  argument :q, :string, allow_nil?: false
  argument :page, :integer
  argument :tags, {:array, :string}
  run fn conn, params -> render(conn, "search.html", params) end
end
```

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

Array arguments are serialized as repeated `name[]=` pairs so `Plug.Conn.Query`
rebuilds them as a list, and an empty array as a bare `name=`, which the request
handler reads as `[]` for an array argument (its constraints still apply).
Optional arguments are omitted when `undefined` *or* `null`, so an explicit
`null` never reaches the server as the string `"null"`. An omitted argument gets
its `default`, so a nilable argument with a default takes no `null` in a GET
query type (it couldn't be told from omitted); send it in the body of a
mutation route to set it to `nil`.

### Mutation Routes — Typed Fetch Functions

POST, PATCH, PUT, and DELETE routes generate async fetch functions with typed inputs:

```elixir
post :login do
  argument :code, :string, allow_nil?: false
  argument :remember_me, :boolean
  run fn conn, params -> handle_login(conn, params) end
end
```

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

The `TypedControllerConfig` interface and `executeTypedControllerRequest` helper are generated once at the top of the file and shared by all mutation functions. See [Lifecycle Hooks](#lifecycle-hooks) for how hooks integrate with this helper.

### Routes with Path Parameters

When a router path includes parameters (e.g., `/organizations/:org_slug`), they become a separate `path` parameter in the generated TypeScript. Every path parameter must have a matching `argument` in the route definition, with `allow_nil?: false` when the parameter is in the path at every mount of the route (codegen fails otherwise; see [Compile-Time Validation](#compile-time-validation)).

For GET routes, path params are interpolated into the path helper:

```elixir
get :settings do
  argument :org_slug, :string, allow_nil?: false
  run fn conn, _params -> render(conn, "settings.html") end
end
```

Router:
```elixir
scope "/organizations/:org_slug", MyAppWeb do
  get "/settings", OrganizationController, :settings
end
```

Generated TypeScript (default `:object` style):
```typescript
export function settingsPath(path: { orgSlug: string }): string {
  return `/organizations/${pathSegment("orgSlug", path.orgSlug)}/settings`;
}
```

Each path param is encoded with `encodeURIComponent`, so a `/` in a value stays inside its segment. A param that is a whole segment (and each segment of a glob) goes through the generated `pathSegment`, which also throws a `TypeError` for `""`, `"."` and `".."`: no encoding can keep those from changing the request path, since URL parsing removes dot segments (`%2E` and `%2E%2E` too) and Plug drops empty ones. `settingsPath({orgSlug: ".."})` would otherwise request `/settings`; it throws instead, and a fetch function given such a value rejects without sending a request. A param after a prefix in its segment (`/files/v:version`) can't form such a segment, so it is only encoded.

A glob segment (`get "/files/*path", …`) takes the rest of the path as a list of segments, so its argument must be `{:array, :string}` (codegen fails otherwise). The helper takes the segments, encodes each and joins them with `/`:

```elixir
get :file do
  argument :path, {:array, :string}, allow_nil?: false
  run fn conn, %{path: segments} -> render(conn, "file.html", segments: segments) end
end
```

```typescript
export function filePath(path: { path: Array<string> }): string {
  return `/files/${path.path.map((segment) => pathSegment("path", segment)).join("/")}`;
}
```

When a GET route has both path params and additional arguments, the path params are placed in a `path` object and the remaining arguments become query parameters:

```elixir
get :members do
  argument :org_slug, :string, allow_nil?: false
  argument :role, :string
  argument :page, :integer
  run fn conn, params -> render(conn, "members.html", params) end
end
```

Router:
```elixir
scope "/organizations/:org_slug", MyAppWeb do
  get "/members", OrganizationController, :members
end
```

Generated TypeScript:
```typescript
export function membersPath(
  path: { orgSlug: string },
  query?: { role?: string | null | undefined; page?: number | null | undefined }
): string {
  const base = `/organizations/${pathSegment("orgSlug", path.orgSlug)}/members`;
  const searchParams = new URLSearchParams();
  if (query?.role !== undefined && query?.role !== null) searchParams.set("role", String(query.role));
  if (query?.page !== undefined && query?.page !== null) searchParams.set("page", String(query.page));
  const qs = searchParams.toString();
  return qs ? `${base}?${qs}` : base;
}
```

For mutation routes, path params are separated from the request body input:

```elixir
patch :update_provider do
  argument :provider, :string, allow_nil?: false
  argument :enabled, :boolean, allow_nil?: false
  argument :display_name, :string
  run fn conn, params -> handle_update(conn, params) end
end
```

Router (inside the quick start's `/auth` scope):
```elixir
scope "/auth", MyAppWeb do
  patch "/providers/:provider", SessionController, :update_provider
end
```

Generated TypeScript:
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

Path parameters are excluded from the input type and placed in the `path` parameter.

### Response Types

Declare `returns` (and optionally `constraints`) on a route to type its response
body, using the same type and constraints syntax as an Ash generic action:

```elixir
post :login do
  argument :code, :string, allow_nil?: false
  argument :remember_me, :boolean

  returns :map

  constraints fields: [
                user_id: [type: :uuid, allow_nil?: false],
                remember_me: [type: :boolean]
              ]

  run fn conn, params ->
    user = log_in!(params.code)
    json(conn, %{userId: user.id, rememberMe: params.remember_me})
  end
end
```

```typescript
export type LoginResult = {userId: UUID, rememberMe: boolean | null};

export async function login(
  input: LoginInput,
  config?: TypedControllerConfig,
): Promise<TypedControllerResponse<LoginResult>> { ... }
```

Fetch functions of routes declaring `returns` send `Accept: application/json`, since
the route is declared to respond with JSON. Headers you pass in `config.headers`
take precedence, so you can still override it per request. Mount these routes in a
pipeline that accepts JSON (`plug :accepts, ["html", "json"]`, or an `:api` scope):
under the stock `:browser` pipeline's `plug :accepts, ["html"]`, as in the
[Quick Start](#2-add-routes-to-your-phoenix-router), the request is refused with a 406.

`TypedControllerResponse<T>` is a `Response` whose `json()` is typed as `T` once
you have checked `ok`. Failed responses (validation errors, server errors, or any
non-2xx status your handler sends) have an `unknown` body:

```typescript
const response = await login({ code });

if (response.ok) {
  const { userId } = await response.json(); // LoginResult
} else {
  const body = await response.json(); // unknown
}
```

`returns` describes plain JSON data, so only these types are supported, at any depth:

| Ash type | TypeScript |
|----------|------------|
| Primitives (`:string`, `:integer`, `:float`, `:boolean`, `:uuid`, dates, …) | The matching scalar type (`string`, `number`, `UUID`, …) |
| `:atom` with `one_of`, `Ash.Type.Enum` modules | String literal union (`"ok" \| "pending"`) |
| `:map`, `:keyword`, `:tuple`, `:struct` **with** `fields` constraints | Object type with exactly those fields (`allow_nil?` fields become `T \| null`) |
| `:map` **without** `fields` constraints (`:keyword` and `:tuple` always need `fields`) | `Record<string, any>` (or your `untyped_map_type`) |
| `:struct` **without** `fields` constraints (or with `fields: []`, unless `instance_of` is an Ash type) | Rejected when the manifest compiles (use an `Ash.TypedStruct`, `fields` constraints or a plain `:map`) |
| `{:array, inner}` | `Array<inner>` (`Array<inner \| null>` with `nil_items?: true`, and for arguments with `remove_nil_items?: true`) |
| `Ash.Type.NewType` of any of the above | Expanded inline, or its alias when it has one (see [Naming the Type](../advanced/custom-types.md#naming-the-type)) |
| A map-like custom type with declared fields | Its exported alias (`Money`, see [Custom Types](../advanced/custom-types.md#generated-typescript)) |
| A scalar custom type | Its TypeScript type, or its alias when it has one (`ULID`, a `ts_alias`) |

Resources, embedded resources (including `:struct` with `instance_of` a resource)
and unions are rejected when the manifest compiles, at any depth, including inside
NewTypes and custom types declared in the manifest module's `custom_types` section.
The handler decides what it loads, so a resource's loaded fields, field policies and
relationships can't be typed for the caller. A named type that contains itself is
rejected too, since result types are expanded inline. The error names the route and
the path to the offending type.

Model those results as typed maps built from the record. The rule is on declared
types, so a typed map filled from a resource is fine:

```elixir
get :current_user do
  returns :map
  constraints fields: [email: [type: :string], name: [type: :string]]

  run fn conn, _params ->
    user = conn.assigns.current_user
    AshTypescript.TypedController.json(conn, %{email: user.email, name: user.name})
  end
end
```

For a union, use a typed map with a field per variant (all `allow_nil?: true`); for
a recursive type, expand it to a fixed depth or send an untyped `:map` field.

Route arguments follow the same rule: a resource, an embedded resource (including
`:struct` with `instance_of` a resource), a union or a recursive type is rejected at
any depth. Declare the fields the client sends as a typed map (or an
`Ash.TypedStruct`), and take resource input through an RPC action:

```elixir
post :save_settings do
  argument :settings, :map,
    allow_nil?: false,
    constraints: [fields: [theme: [type: :string], page_size: [type: :integer]]]

  run fn conn, %{settings: settings} -> ... end
end
```

Field names inside `fields` constraints must be representable in TypeScript, since
the generated types and the request use each field's client name (made by the
`output_field_formatter`), which the request handler converts back to the field
name: names with a `?` or an underscore before a digit (`is_active?`, `line_1`),
or that aren't valid identifiers (`:"foo-bar"`), are rejected. Rename them (`is_active`, `line1`), or move the fields into an
`Ash.Type.NewType` whose `typescript_field_names/0` maps them (see
[Map Type Field Mapping](../advanced/field-name-mapping.md#map-type-field-mapping)).
The same applies to fields inside argument types.

The handler still sends the response itself. To make the body match the generated
result type, send it with `AshTypescript.TypedController.json/2`. It formats the data
against the route's `returns` type, applying your `output_field_formatter` and any
`typescript_field_names` mappings at every level:

```elixir
run fn conn, params ->
  user = log_in!(params.code)
  AshTypescript.TypedController.json(conn, %{user_id: user.id, remember_me: params.remember_me})
end
# => {"userId": "…", "rememberMe": true}
```

Each typed map and struct in the result is sent with its declared fields only,
under their client names; other keys are dropped. Struct values (an
`Ash.TypedStruct`, `%Money{}`) are formatted like maps.

Pass maps with atom keys for typed containers. For a non-200 status, call
`Plug.Conn.put_status/2` first. To format without sending, use
`AshTypescript.TypedController.format_result/2`. Both raise if the route has no
`returns`. If you send the body some other way, matching the declared type is up to you.

Routes without `returns` keep returning a plain `Promise<Response>`.

#### GET Routes with `returns`

A GET route that declares `returns` is a JSON endpoint, so in `:full` mode it gets a
fetch function next to its path helper. The function takes the path helper's
parameters plus `config`, and builds the URL by calling the helper:

```typescript
export async function search(
  query: { q: string; page?: number | null | undefined },
  config?: TypedControllerConfig,
): Promise<TypedControllerResponse<SearchResult>> {
  return executeTypedControllerRequest(searchPath(query), "GET", "search", undefined, config, { Accept: "application/json" });
}
```

GET requests carry no body, so no `Content-Type` header is sent. Hooks, `customFetch`,
`fetchOptions` and `config.headers` behave exactly as they do for mutation routes.

GET routes **without** `returns` (page renders, redirects, …) still only get a path
helper. In `:paths_only` mode no route gets a fetch function, but result types are
still exported, so you can type the body when fetching a path helper's URL yourself.

### Function Parameter Order

Generated functions follow this parameter order:

1. **`path`** (if route has path params): `path: { param: Type }`
2. **`input`** for a mutation route with non-path arguments (`input: <Route>Input`), or **`query`** for a GET route (an inline object, optional when no argument is required)
3. **`config`** (always optional, fetch functions only): `config?: TypedControllerConfig`

## Multi-Mount Routes

When a controller is mounted at multiple paths, AshTypescript uses the Phoenix `as:` option to disambiguate:

```elixir
scope "/admin", MyAppWeb, as: :admin do
  get "/auth", SessionController, :auth
  post "/login", SessionController, :login
end

scope "/app", MyAppWeb, as: :app do
  get "/auth", SessionController, :auth
  post "/login", SessionController, :login
end
```

Generated TypeScript uses scope prefixes:

```typescript
// Admin scope
export function adminAuthPath(): string { return "/admin/auth"; }
export async function adminLogin(input: AdminLoginInput, config?: TypedControllerConfig): Promise<Response> { ... }

// App scope
export function appAuthPath(): string { return "/app/auth"; }
export async function appLogin(input: AppLoginInput, config?: TypedControllerConfig): Promise<Response> { ... }
```

If a route is mounted at multiple paths with the same Phoenix helper name (scopes without unique `as:` options, or two mounts in one scope), codegen fails with an error that says to give each mount its own `as:`, on the route or its scope. A mount without `as:` gets the unprefixed names (`loginPath`, next to `adminLoginPath`). Router entries at one path that differ only in verb, such as the PATCH and PUT that `resources … only: [:update]` mounts, are one mount: the helper uses the route's DSL verb.

## Base Path

When your frontend is deployed separately from the backend (e.g., a standalone SPA calling an API on a different domain), you can configure a base path that is prepended to all generated route URLs:

```elixir
config :ash_typescript,
  typed_controller_base_path: "https://api.example.com"
```

Generated TypeScript:

```typescript
const _basePath = "https://api.example.com";

export function authPath(): string {
  return `${_basePath}/auth`;
}

export async function login(
  input: LoginInput,
  config?: TypedControllerConfig,
): Promise<Response> {
  return executeTypedControllerRequest(
    `${_basePath}/auth/login`, "POST", "login", JSON.stringify(input), config,
  );
}
```

### Runtime Expressions

For dynamic base paths (e.g., from environment variables or app config), use `{:runtime_expr, "..."}`:

```elixir
config :ash_typescript,
  typed_controller_base_path: {:runtime_expr, "AppConfig.getBasePath()"}
```

This embeds the expression directly in the generated code:

```typescript
const _basePath = AppConfig.getBasePath();

export function authPath(): string {
  return `${_basePath}/auth`;
}
```

This follows the same `{:runtime_expr, "..."}` pattern used by [Dynamic RPC Endpoints](../reference/configuration.md#dynamic-rpc-endpoints).

When `typed_controller_base_path` is not set or is `""` (the default), no `_basePath` variable is generated and paths remain as plain strings (e.g., `"/auth"`).

## Paths-Only Mode

If you only need path helpers (no fetch functions), use the `:paths_only` mode:

```elixir
config :ash_typescript,
  typed_controller_mode: :paths_only
```

This generates path helpers for all routes, skipping input types and fetch functions. The result types of routes with `returns`, and the Zod/Valibot schemas of route arguments, are still generated. Useful when you handle mutations via a different client library or directly with `fetch`.

The [lifecycle hook](#lifecycle-hooks) settings apply only in `:full` mode, since only fetch functions call hooks. The [custom imports](#custom-imports) (`typed_controller_import_into_generated` and `import_into_generated`) are added to the routes file in both modes.

## Namespaces

Typed controllers support namespaces for organizing generated route helpers into separate files — the same concept as [RPC namespaces](../features/developer-experience.md#namespaces).

### Configuration

Set a default namespace at the controller level, and optionally override per-route:

```elixir
defmodule MyApp.Session do
  use AshTypescript.TypedController

  import Phoenix.Controller

  typed_controller do
    module_name MyAppWeb.SessionController
    namespace "auth"  # Default namespace for all routes

    get :auth do
      run fn conn, _params -> render(conn, "auth.html") end
    end

    post :login do
      run fn conn, _params -> handle_login(conn) end
      argument :code, :string, allow_nil?: false
    end

    # This route goes into a different namespace
    get :profile do
      namespace "account"  # Overrides the controller-level "auth"
      run fn conn, _params -> render(conn, "profile.html") end
    end
  end
end
```

### Precedence

Route-level namespace overrides controller-level. Routes without any namespace go into the main routes file.

### Generated Output

With `enable_controller_namespace_files: true`, code generation produces:
- `routes.ts` — every route helper, as without namespaces
- `auth.ts` — re-exports `authPath`, `login`, `LoginInput`, etc. from `routes.ts`
- `account.ts` — re-exports `profilePath`

The namespace files are written next to `routes_output_file`, or into `controller_namespace_output_dir`. Without the option, namespaces have no effect on the output.

## JSDoc `@see` Tags

Use the `see` option to add cross-references between related routes:

```elixir
post :login do
  see [:auth, :logout]
  argument :code, :string, allow_nil?: false
  run fn conn, params -> handle_login(conn, params) end
end
```

Generated TypeScript includes `@see` tags in the JSDoc comments:

```typescript
/**
 * POST /auth/login
 * @see authPath
 * @see logout
 */
export async function login(input: LoginInput, config?: TypedControllerConfig): Promise<Response> {
  ...
}
```

Each `@see` tag names the referenced route's generated function: its fetch function, or its path helper when it has none (`:auth` here is a GET page, so `authPath`).

## Lifecycle Hooks

Lifecycle hooks let you intercept typed controller requests to add custom behavior like authentication headers, logging, or telemetry.

### Configuration

```elixir
config :ash_typescript,
  typed_controller_before_request_hook: "RouteHooks.beforeRequest",
  typed_controller_after_request_hook: "RouteHooks.afterRequest",
  typed_controller_hook_context_type: "RouteHooks.RouteHookContext",
  typed_controller_import_into_generated: [
    %{import_name: "RouteHooks", file: "assets/js/routeHooks.ts"}
  ]
```

### Hook Signatures

**beforeRequest** — called before the HTTP request, can modify config:

```typescript
export async function beforeRequest(
  actionName: string,
  config: TypedControllerConfig,
): Promise<TypedControllerConfig> {
  // Add auth headers, set credentials, start timing, etc.
  return {
    ...config,
    fetchOptions: { ...config.fetchOptions, credentials: "include" },
  };
}
```

**afterRequest** — called after the HTTP request completes, with the `Response` (the routes file doesn't parse the body, so there is no parsed result as in the RPC hooks):

```typescript
export async function afterRequest(
  actionName: string,
  response: Response,
  config: TypedControllerConfig,
): Promise<void> {
  // Log, measure timing, report errors, etc.
  console.log(`[${actionName}] status: ${response.status}`);
}
```

`actionName` is the route's name under `output_field_formatter` (`"updateProvider"` for `:update_provider`), without a scope prefix, so it is the same at every mount of a multi-mount route (`adminLogin` and `appLogin` both pass `"login"`). GET fetch functions of routes with `returns` call the hooks too.

### Hook Context

When hooks are enabled, the `TypedControllerConfig` interface includes an optional `hookCtx` field typed to your configured context type. This lets you pass per-request metadata (like timing flags or custom headers) through the request lifecycle:

```typescript
await login(
  { code: "abc123" },
  {
    hookCtx: { enableLogging: true, enableTiming: true },
  },
);
```

## Custom Imports

Use `typed_controller_import_into_generated` to add custom TypeScript imports to the generated routes file. This is typically used alongside lifecycle hooks. The routes file also imports every `import_into_generated` entry (the modules custom types' `ts_type`s refer to), deduplicated by `import_name` (a `typed_controller_import_into_generated` entry wins). Both lists are imported in `:full` and `:paths_only` mode:

```elixir
config :ash_typescript,
  typed_controller_import_into_generated: [
    %{import_name: "RouteHooks", file: "assets/js/routeHooks.ts"},
    %{import_name: "Analytics", file: "assets/js/analytics.ts"}
  ]
```

Generated output:

```typescript
import * as RouteHooks from "./routeHooks";
import * as Analytics from "./analytics";
```

## Validation Schema Generation (Zod & Valibot)

When `generate_zod_schemas: true` is configured, every route with non-path arguments — mutations and GET routes alike — also generates a Zod validation schema:

```typescript
export type LoginInput = {
  code: string;
  rememberMe?: boolean | null | undefined;
};

export const loginZodSchema = z.object({
  code: z.string().min(1),
  rememberMe: z.boolean().nullable().optional(),
});
```

When `generate_valibot_schemas: true` is configured, equivalent Valibot schemas are generated as well:

```typescript
export const loginValibotSchema = v.object({
  code: v.pipe(v.string(), v.minLength(1)),
  rememberMe: v.optional(v.nullable(v.boolean())),
});
```

The schemas use the same `zod_import_path`/`valibot_import_path` and `zod_schema_suffix`/`valibot_schema_suffix` settings as RPC schemas, and are emitted into the shared schema files (`ash_zod.ts` / `ash_valibot.ts`) rather than the routes file.

If a route name collides with an RPC action name (both would generate the same schema constant), set `zod_schema_name` / `valibot_schema_name` on the route to rename its schemas.

For GET routes the schema validates the same query object the path helper takes, which makes it useful for validating a form before building the URL:

```typescript
import { searchPath } from "./ash_routes";
import { searchZodSchema } from "./ash_zod";

const query = searchZodSchema.parse(formValues);
const url = searchPath(query);
```

## Error Handling

### Error Handler

Configure a custom error handler to transform validation errors before they are sent to the client:

```elixir
config :ash_typescript,
  typed_controller_error_handler: {MyApp.ErrorHandler, :handle, []}
```

The handler is called for each error (both 422 validation errors and 500 server
errors). It receives the error map — atom-keyed, in the internal
`%{type:, message:, short_message:, vars:, fields:, path:}` shape — and a
context map containing the route name and source module:

```elixir
defmodule MyApp.ErrorHandler do
  def handle(error, %{route: route_name, source_module: _module}) do
    # Transform, log, or filter errors
    # Return nil to suppress the error, or a modified error map
    error
    |> Map.put(:severity, "warning")
    |> Map.put(:route, route_name)
  end
end
```

Handlers run *before* field-name formatting, so use snake_case atom keys — any
key you add is formatted along with the rest (`:severity` is sent as
`severity`, `:retry_after` as `retryAfter` under the default `:camel_case`).

You can also pass a module implementing `handle_error/2`:

```elixir
config :ash_typescript,
  typed_controller_error_handler: MyApp.ErrorHandler
```

### Show Raised Errors

By default, unhandled exceptions in route handlers — and handlers that return something other than a `%Plug.Conn{}` — return a generic "Internal server error" message. For development, you can expose the actual error detail:

```elixir
# config/dev.exs
config :ash_typescript,
  typed_controller_show_raised_errors: true
```

When enabled, error responses include the exception's own message (or the inspected handler return value) instead of the generic one: in 500s, in the 4xx of an exception with its own status, and in the 422 of an argument whose type returns an exception as its error. **Do not enable in production.** An exception answered with a 500 or higher is reraised whatever this setting is, so your error reporting sees it.

## Configuration Reference

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `router` | module | `nil` | Phoenix router for path introspection |
| `routes_output_file` | string | Auto-derived as `ash_routes.ts` | Output file path for route helpers |
| `typed_controller_mode` | `:full` or `:paths_only` | `:full` | Generation mode |
| `typed_controller_path_params_style` | `:object` or `:args` | `:object` | Path params style (see below) |
| `typed_controller_base_path` | string or `{:runtime_expr, string}` | `""` | Base URL prefix for all generated route URLs |
| `typed_controller_before_request_hook` | string or nil | `nil` | Function called before requests |
| `typed_controller_after_request_hook` | string or nil | `nil` | Function called after requests |
| `typed_controller_hook_context_type` | string | `"Record<string, any>"` | TypeScript type for hook context |
| `typed_controller_import_into_generated` | list of maps | `[]` | Custom imports for generated file |
| `typed_controller_error_handler` | MFA tuple, module, or nil | `nil` | Custom error transformation handler |
| `typed_controller_show_raised_errors` | boolean | `false` | Send the messages of exceptions, including what a handler returned instead of a conn. For development only |
| `enable_controller_namespace_files` | boolean | `false` | Generate separate files for namespaced routes |
| `controller_namespace_output_dir` | string or nil | `nil` | Directory for namespace files (defaults to `routes_output_file` dir) |

Route generation covers the controllers listed in the manifest module's `typed_controllers:` option (not a config key; see [Quick Start](#3-configure-code-generation)). `router` is needed for path introspection: without it (or for a route the router doesn't mount), the route's helpers are still generated, with an empty path (`""`, also when a base path is set), and no error. Codegen warns about each route the router doesn't mount, and once when no `router` is configured. It also warns about a route the router mounts with another verb than the DSL declares. `routes_output_file` auto-derives as `ash_routes.ts` in the `output_file` directory (`assets/js/ash_routes.ts` when `output_file` is unset too).

Route helpers are part of AshTypescript's multi-file output architecture — shared types and Zod/Valibot schemas are generated into separate files that both RPC and controller code import from. Without RPC output (no `output_file`), the shared types file holds only the aliases the routes use (`UUID`, `Decimal`, the aliases of custom types and NewTypes), and isn't written when they use none; the Zod/Valibot files hold the route schemas and the custom-type schemas that reach no resource or embedded resource, no resource schemas. See [Configuration Reference — Multi-File Output](../reference/configuration.md#multi-file-output) for the full file layout.

### Path Params Style

Controls how path parameters are represented in all generated TypeScript functions (GET path helpers, mutation path helpers, and mutation action functions):

- **`:object`** (default) — path params are wrapped in a `path: { ... }` object:
  ```typescript
  settingsPath(path: { orgSlug: string })
  updateProvider(path: { provider: string }, input: UpdateProviderInput, config?)
  ```

- **`:args`** — path params are flat positional arguments:
  ```typescript
  settingsPath(orgSlug: string)
  updateProvider(provider: string, input: UpdateProviderInput, config?)
  ```

  A path param whose client name is a JavaScript reserved word can't be a parameter name, so it's bound as the name plus `Param` (`/items/:new`):
  ```typescript
  export function showItemPath(newParam: string): string {
    return `/items/${pathSegment("new", newParam)}`;
  }
  ```
  Positional parameter names aren't part of the API, so callers don't change. Under `:object` the key stays `path: { new: string }`.

## Compile-Time Validation

AshTypescript validates typed controllers at compile time:

- **Unique route names** — no duplicates within a module (across controllers: see the codegen checks below)
- **No `:action` or `:call` routes** — the generated controller defines a function per route, and those would replace Phoenix's own dispatch, so every request would run that route ("Routes named :action: …")
- **Handlers present** — every route must have a `run` handler
- **Valid argument and `returns` types** — all types must be valid Ash types, and their constraints must be valid for the type
- **Plain-data arguments and `returns`** — no resources, embedded resources, unions or recursive types, at any depth (checked when the manifest module compiles, which raises)
- **Valid names for TypeScript** — checked when the manifest module compiles, with every other generated name, using the manifest's formatter. Route names can't contain `?` or an underscore before a digit, and every name generated for a route (fetch function, path helper, input and result types, schemas, a `zod_schema_name` or `valibot_schema_name` you set included) must be a valid identifier that isn't a JavaScript reserved word, and the input and result type names can't be a predefined TypeScript type name (`string`, `any`, …). So a route with a fetch function (a mutation, or a GET with `returns`, in `:full` mode) can't be named by a reserved word under the output formatter (`:delete`, `:new`, `:import`, …; `:delete_item` is fine), nor can a `zod_schema_name "class"`. A GET without `returns`, or any route under `typed_controller_mode: :paths_only`, only gets a path helper, so `get :new` (the usual "new" page) is fine. The check goes by the DSL verb: give a route the verb the router mounts it with (codegen warns when they differ). When the router's verb gives a route a fetch function its DSL verb doesn't (`get :delete` mounted with `delete`), codegen fails with "Typed controller routes get a fetch function from the router's verb whose name is a JavaScript reserved word" if that name is reserved. Argument names and the field names inside `returns` and argument types (`fields` constraints, at any depth) must be valid identifiers once formatted, without `?` or an underscore before a digit. A failure raises "Invalid generated names found." with a line per problem:

  ```
    Route :delete of MyApp.Session:
      - function "delete", a JavaScript reserved word: rename the route, for example :delete_item

    Route :sign_in of MyApp.Session:
      - zod schema "class" (zod_schema_name), a JavaScript reserved word: change zod_schema_name
  ```

  Only controllers listed in the manifest module's `typed_controllers:` are checked.

They fail at different points. A missing `run`, an argument or `returns` type that
isn't an Ash type, and constraints that aren't valid for the type fail the
controller module's compilation outright. Duplicate route names are a Spark
verifier error: like all verifier errors, it is reported as a warning when the
module compiles (so `mix compile --warnings-as-errors` fails), and
`mix ash_typescript.codegen` fails with the same error instead of generating code.

Routes and path parameters are also validated at codegen time:

- **Unique generated names across controllers** — a route's names (path helper, fetch function, input and result types, schemas) come from its name, so two controllers with a `get :index` would both declare `indexPath`. Codegen fails, listing each clashing name and the routes that generate it ("Typed controller routes generate the same TypeScript names: - indexPath: MyApp.Admin :index, MyApp.Public :index"); rename one of the routes
- Every `:param` in the router path must have a matching DSL argument
- **Glob arguments are string arrays** — the argument of a glob segment (`*path`) must be `{:array, :string}` ("Route :file has the glob segment *path in its path…")
- **URL arguments are scalars** — arguments sent in the URL are written with `String(...)`, so they must be scalar types. That means a route's path params, and every argument of a GET route (its query string). A GET query argument may also be an array of scalars (sent as `name[]=` pairs). A map, struct, keyword, tuple, union or resource argument there fails codegen ("Route :search sends the arguments :range in its URL…"). Use a scalar, or make the route a POST, PATCH, PUT or DELETE so the argument goes in the JSON body.
- **Always-present path params** must have `allow_nil?: false` — if a path parameter exists at every mount of a route, it is always provided by the router and can never be nil
- **Sometimes-present path params** must have `allow_nil?: true` — if a route is mounted at multiple paths and a parameter only appears at some mounts, it will be nil at the others

```elixir
# ✅ Correct — :provider is always a path param, so allow_nil?: false
get :provider_page do
  argument :provider, :string, allow_nil?: false
  run fn conn, _params -> render(conn, "provider.html") end
end

# ✅ Correct — :id is only a path param at /admin/pages/:id, nil at /app/pages
get :page do
  argument :id, :string  # allow_nil?: true (default) is correct here
  run fn conn, _params -> render(conn, "page.html") end
end
```

## Next Steps

- [Configuration Reference](../reference/configuration.md) - Full configuration options
- [Mix Tasks Reference](../reference/mix-tasks.md) - Code generation commands
- [Troubleshooting](../reference/troubleshooting.md) - Common issues
