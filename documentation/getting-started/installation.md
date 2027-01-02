<!--
SPDX-FileCopyrightText: 2025 Torkild G. Kjevik
SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>

SPDX-License-Identifier: MIT
-->

# Installation

This guide walks you through installing AshTypescript in your Phoenix application.

## Prerequisites

- Elixir 1.18 or later
- Phoenix application with Ash 3
- Node.js 18+ (for TypeScript)

## Interactive Installation (Recommended)

Run the installer and follow the interactive prompts:

```bash
mix igniter.install ash_typescript
```

You'll be asked to choose:

1. **Frontend framework** — React, Vue, Svelte, SolidJS, or none
2. **Bundler** — esbuild (Phoenix default) or Vite (asked only for a framework, and only when `phoenix_vite` is already set up, i.e. `assets/vite.config.mjs` exists)
3. **Package manager** — npm or Bun (asked only for a framework with esbuild)
4. **Inertia.js** — optional SSR support (asked only for React, Vue or Svelte with esbuild)

To use Vite in a project without `phoenix_vite`, pass `--framework` and `--bundler vite` on the command line (see [Skipping Prompts](#skipping-prompts)): the installer adds the `phoenix_vite` dependency only when both are given there. Without them it uses esbuild without asking, and the closing notice says how to rerun with `--bundler vite`. `--bundler` without a framework stops the install with an error.

The installer sets up everything: dependencies, configuration, RPC controller, routes, and, when you pick a framework, framework entry points and a landing page at `/ash-typescript`.

> **API-only backend?** If your frontend lives in a separate project (e.g., a standalone Next.js or SvelteKit app) and you're only using Phoenix as an API, choose **"None"** when prompted for a framework. The installer will set up the RPC controller and routes without any frontend scaffolding. You can then point your external frontend at the generated TypeScript types — see [Frontend Frameworks](frontend-frameworks.md) for details on meta-framework setups.
> The framework options are for when you want to serve your frontend pages from the same Phoenix project.
> The installer mounts the RPC routes in `scope "/"`, which in a generated Phoenix app pipes through `:browser` and so checks the CSRF token. If your frontend doesn't send it (for example with token auth), move the routes under an `:api` scope, as in [Configuration Pattern](frontend-frameworks.md#configuration-pattern).

### Skipping Prompts

If you already know what you want, pass the options directly. Options you leave out are still asked for, unless you add `--yes`, which takes the defaults:

```bash
# React + esbuild
mix igniter.install ash_typescript --framework react

# Vue + Vite
mix igniter.install ash_typescript --framework vue --bundler vite

# Svelte + esbuild + Bun
mix igniter.install ash_typescript --framework svelte --bun

# React + Inertia.js SSR
mix igniter.install ash_typescript --framework react --inertia

# RPC only, no frontend framework
mix igniter.install ash_typescript --yes
```

### Installer Options

| Option | Values | Default | Description |
|--------|--------|---------|-------------|
| `--framework` | `react`, `vue`, `svelte`, `solid` | prompted | Frontend framework |
| `--bundler` | `esbuild`, `vite` | prompted with a framework when `assets/vite.config.mjs` exists, else `esbuild` (also with `--yes`) | Asset bundler. Needs a framework (an error otherwise); `vite` adds `phoenix_vite` only together with `--framework` |
| `--bun` | flag | prompted with a framework and esbuild (npm otherwise, and with `--yes`) | Use Bun instead of npm |
| `--inertia` | flag | prompted where it applies (off with `--yes`) | Add Inertia.js SSR. Needs a framework other than `solid` and the esbuild bundler; with no framework, `--framework solid` or `--bundler vite` the installer reports an error |
| `--yes` | flag | | Skip prompts, use defaults |

### What the Installer Creates

**Always created:**
- AshTypescript configuration in `config/config.exs` (including the required `manifest` key)
- RPC profile at `lib/my_app/rpc_profile.ex`, and `config :my_app, rpc_debug_errors?: true` in `config/dev.exs`, which makes it send error details in development
- Manifest module at `lib/my_app/ash_typescript_manifest.ex`
- RPC controller at `lib/my_app_web/controllers/ash_typescript_rpc_controller.ex`
- RPC routes (`/rpc/run` and `/rpc/validate`) in your router

**With a framework:**
- Framework entry point (`assets/js/index.tsx` or `index.ts`)
- Framework-specific build configuration (esbuild args or Vite plugins)
- SPA layout (`spa_root.html.heex`) and page controller
- Landing page at `/ash-typescript` with animated getting-started guide
- `package.json` with framework dependencies

**With Inertia:**
- Inertia.js dependency and configuration
- SSR entry point and esbuild profile
- Inertia layout, pipeline, and routes
- `Inertia.SSR` child in your application supervisor

## Manual Installation

If you prefer manual setup, add to your `mix.exs`:

```elixir
defp deps do
  [
    {:ash_typescript, "~> 0.21"}
  ]
end
```

Then run:

```bash
mix deps.get
```

### 1. Add Resource Extension

All resources accessible through TypeScript must use the `AshTypescript.Resource` extension:

```elixir
defmodule MyApp.Todo do
  use Ash.Resource,
    domain: MyApp.Domain,
    # Any data layer works — Ets keeps this example self-contained.
    # In a real app you'd typically use AshPostgres.DataLayer.
    data_layer: Ash.DataLayer.Ets,
    extensions: [AshTypescript.Resource]

  typescript do
    type_name "Todo"
  end

  attributes do
    uuid_primary_key :id

    attribute :title, :string do
      allow_nil? false
      public? true
    end

    attribute :completed, :boolean do
      default false
      public? true
    end
  end

  actions do
    # create/update must accept the attributes clients are allowed to set
    defaults [:read, :destroy, create: [:title, :completed], update: [:title, :completed]]
  end
end
```

### 2. Configure Domain

Add the RPC extension to your domain and expose actions:

```elixir
defmodule MyApp.Domain do
  use Ash.Domain, extensions: [AshTypescript.Rpc]

  typescript_rpc do
    resource MyApp.Todo do
      rpc_action :list_todos, :read
      rpc_action :get_todo, :read, get_by: [:id]
      rpc_action :create_todo, :create
      rpc_action :update_todo, :update
      rpc_action :destroy_todo, :destroy
    end
  end

  resources do
    resource MyApp.Todo
  end
end
```

### 3. Create RPC Controller

```elixir
defmodule MyAppWeb.AshTypescriptRpcController do
  use MyAppWeb, :controller

  def run(conn, _params), do: AshRpc.Plug.run(conn, AshTypescript.RpcProfile)

  def validate(conn, _params), do: AshRpc.Plug.validate(conn, AshTypescript.RpcProfile)
end
```

`AshRpc.Plug.run/2` and `AshRpc.Plug.validate/2` run the request against
AshTypescript's RPC profile and send the JSON response themselves. Success or
failure is in the body: errors an action returns are sent with HTTP 200, and an
action that raises is answered with an error status (usually 500), after which
the exception is reraised for Phoenix and your error reporting. They read actor,
tenant and context from the conn (`Ash.PlugHelpers`). If you need the response map instead — to
post-process it or render it yourself — call
`AshRpc.run_action(AshTypescript.RpcProfile, conn, params)` /
`AshRpc.validate_action(AshTypescript.RpcProfile, conn, params)`. See
[Calling the Runtime from Elixir](#calling-the-runtime-from-elixir).

### 4. Add Routes

```elixir
scope "/", MyAppWeb do
  pipe_through :browser

  post "/rpc/run", AshTypescriptRpcController, :run
  post "/rpc/validate", AshTypescriptRpcController, :validate
end
```

### 5. Create the Manifest Module

AshTypescript needs an app-wide manifest module — the compile-time source of truth that both codegen and the runtime read from. Codegen raises without it.

```elixir
# lib/my_app/ash_typescript_manifest.ex
defmodule MyApp.AshTypescriptManifest do
  use AshTypescript.Manifest, otp_app: :my_app
end
```

The installer also creates an RPC profile of your own, `MyApp.RpcProfile`, which shows error details in development. To add it by hand, see [Your own profile](../reference/configuration.md#your-own-profile).

### 6. Configure AshTypescript

```elixir
config :ash_typescript,
  manifest: MyApp.AshTypescriptManifest,
  output_file: "assets/js/ash_rpc.ts",
  # The URLs the generated client posts to (client-side only: they don't mount routes)
  run_endpoint: "/rpc/run",
  validate_endpoint: "/rpc/validate",
  output_field_formatter: :camel_case,
  # Generates the validate* functions (default false; the installer sets it)
  generate_validation_functions: true
```

The installer writes a few more keys, all set to their defaults. See [Configuration](../reference/configuration.md) for every option.

## Generate TypeScript Types

```bash
# Generate for all Ash extensions (includes AshTypescript)
mix ash.codegen

# Or generate only AshTypescript output
mix ash_typescript.codegen
```

Types can also be regenerated automatically in development: add `AshPhoenix.Plug.CheckCodegenStatus` (from the `ash_phoenix` package; AshTypescript doesn't depend on it, so add it to your deps) to your endpoint (it shows an error page when generated files are stale), and optionally set `config :ash_typescript, always_regenerate: true` in `config/dev.exs` to have it silently rewrite the files instead.

## Calling the Runtime from Elixir

`AshRpc.run_action/4` and `AshRpc.validate_action/4` take the profile, a
source, the request params (as the client sends them) and options, and return
the client-formatted response map: `%{"success" => true, "data" => ...}` or
`%{"success" => false, "errors" => [...]}`. They never return tuples, and an
exception raised while handling the request is logged and returned as a
generic failure response (`internal_error` with an `errorId` for a plain
exception).

The source supplies the actor, tenant and Ash context:

- a `%Plug.Conn{}` (read with `Ash.PlugHelpers`),
- a `%Phoenix.Socket{}` (read from `socket.assigns[:ash_actor]`,
  `[:ash_tenant]` and `[:ash_context]`),
- an `%AshRpc.Context{actor: ..., tenant: ..., context: %{}}`, for calls with
  no conn or socket, such as LiveViews or background jobs.

A `tenant` param overrides the source's tenant.

```elixir
AshRpc.run_action(
  AshTypescript.RpcProfile,
  %AshRpc.Context{actor: current_user, tenant: org_id},
  %{"action" => "list_todos", "fields" => ["id", "title"]}
)
```

Options:

- `manifest:` runs against the given `%Ash.Info.Manifest{}` instead of the
  configured manifest module's (see
  [Testing with another formatter](../advanced/field-name-mapping.md#testing-with-another-formatter)).
- `entrypoint:` runs the given entrypoint and ignores the `action` param. Typed
  queries use it (see [Typed Queries](../guides/typed-queries.md)).

## Verify Installation

```typescript
import { listTodos, createTodo } from './ash_rpc';

// If this compiles without errors, installation is complete!
```

## Next Steps

- [Your First RPC Action](first-rpc-action.md) — Create and use your first type-safe API call
- [Frontend Frameworks](frontend-frameworks.md) — Framework integration patterns and meta-framework SPAs
- [Typed Controllers](../guides/typed-controllers.md) — Generate TypeScript helpers for controller routes
- [Configuration Reference](../reference/configuration.md) — Full configuration options
