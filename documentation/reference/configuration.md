<!--
SPDX-FileCopyrightText: 2025 Torkild G. Kjevik
SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>

SPDX-License-Identifier: MIT
-->

# Configuration Reference

This document provides a comprehensive reference for all AshTypescript configuration options.

## Application Configuration

Configure AshTypescript in your `config/config.exs` file:

```elixir
# config/config.exs
config :ash_typescript,
  # Manifest module (required — see "Manifest Module" below)
  manifest: MyApp.AshTypescriptManifest,

  # File generation (multi-file architecture)
  output_file: "assets/js/ash_rpc.ts",  # Required for RPC generation (skipped when unset)
  types_output_file: nil,             # Auto-derives as ash_types.ts in output_file dir
  zod_output_file: nil,               # Auto-derives as ash_zod.ts in output_file dir
  valibot_output_file: nil,           # Auto-derives as ash_valibot.ts in output_file dir

  # RPC endpoints
  run_endpoint: "/rpc/run",
  validate_endpoint: "/rpc/validate",

  # Field formatting
  output_field_formatter: :camel_case,

  # Multitenancy
  require_tenant_parameters: false,

  # Validation schema generation
  generate_zod_schemas: false,
  zod_import_path: "zod",
  zod_schema_suffix: "ZodSchema",
  generate_valibot_schemas: false,
  valibot_import_path: "valibot",
  valibot_schema_suffix: "ValibotSchema",

  # Validation functions
  generate_validation_functions: false,

  # Phoenix channel-based RPC actions
  generate_phx_channel_rpc_actions: false,
  phoenix_import_path: "phoenix",

  # Custom type imports
  import_into_generated: [],

  # Custom types are declared in the manifest module's `custom_types`
  # section, not in config.

  # Extra imports for the generated schema files, so a `custom_types` entry's
  # `zod` / `valibot` can name a schema you authored in TypeScript
  zod_import_into_generated: [],
  valibot_import_into_generated: [],

  # TypeScript type for untyped maps
  untyped_map_type: "Record<string, any>",

  # RPC resource warnings
  warn_on_missing_rpc_config: true,
  warn_on_non_rpc_references: true,

  # Typed channel warnings
  warn_on_non_public_publications: true,

  # Typed controllers/channels missing from the manifest
  warn_on_unlisted_typed_modules: true,

  # RPC namespace files
  enable_namespace_files: false,      # Write a re-export file per RPC namespace
  namespace_output_dir: nil,          # Directory for RPC namespace files (defaults to output_file dir)

  # Typed channel event subscriptions (channels are listed on the manifest module)
  typed_channels_output_file: nil,

  # Typed controllers (controllers are listed on the manifest module)
  router: nil,
  routes_output_file: nil,
  typed_controller_mode: :full,
  typed_controller_path_params_style: :object,
  typed_controller_base_path: "",             # Base URL prefix for all generated route URLs
  enable_controller_namespace_files: false,  # Generate separate files for namespaced routes
  controller_namespace_output_dir: nil,       # Directory for controller namespace files

  # Typed controller lifecycle hooks
  typed_controller_before_request_hook: nil,
  typed_controller_after_request_hook: nil,
  typed_controller_hook_context_type: "Record<string, any>",
  typed_controller_import_into_generated: [],

  # Typed controller error handling
  typed_controller_error_handler: nil,
  typed_controller_show_raised_errors: false,

  # Dev codegen behavior
  always_regenerate: false,

  # Get action behavior
  not_found_error?: true,

  # Developer experience - JSDoc
  add_ash_internals_to_jsdoc: false,
  source_path_prefix: nil,

  # Developer experience - Manifest
  manifest_file: nil,
  add_ash_internals_to_manifest: false,

  # Machine-readable JSON manifest (for third-party integrations)
  json_manifest_file: nil,
  json_manifest_filename_format: :relative
```

Codegen also reads one Ash setting: `config :ash, default_page_type` (`:offset` by default). On an action that supports both offset and keyset pagination, a page with only `limit` is typed as that page type, as Ash returns it. Codegen reads it when it runs, so set it in `config/config.exs`, not only in `config/runtime.exs`. See [Querying Data](../guides/querying-data.md#keyset-cursor-based-pagination).

## Multi-File Output

AshTypescript generates multiple TypeScript files, each with a specific responsibility:

| File | Config Key | Default | Contents |
|------|-----------|---------|----------|
| RPC functions | `output_file` | — (required for RPC generation; the installer sets `assets/js/ash_rpc.ts`) | RPC functions, hook types, helpers |
| Shared types | `types_output_file` | Auto-derived as `ash_types.ts` | Type aliases, resource schemas, filter types, utility types |
| Shared Zod schemas | `zod_output_file` | Auto-derived as `ash_zod.ts` | Zod schemas for all resources, RPC actions, and typed controller routes (when `generate_zod_schemas: true`) |
| Shared Valibot schemas | `valibot_output_file` | Auto-derived as `ash_valibot.ts` | Valibot schemas for all resources, RPC actions, and typed controller routes (when `generate_valibot_schemas: true`) |
| Route helpers | `routes_output_file` | Auto-derived as `ash_routes.ts` (`assets/js/ash_routes.ts` without `output_file`) | Path helpers, typed fetch functions, controller input types, result types (`<Route>Result`) and, in `:full` mode, `TypedControllerResponse` (generated when the manifest module lists typed controllers) |
| Typed channel functions | `typed_channels_output_file` | `nil` (disabled) | Channel factory, subscription helpers, cleanup functions |
| RPC namespace re-exports | `namespace_output_dir` | Same dir as `output_file` | Per-namespace re-export files (when `enable_namespace_files: true`) |
| Controller namespace re-exports | `controller_namespace_output_dir` | Same dir as `routes_output_file` | Per-namespace re-export files (when `enable_controller_namespace_files: true`) |

`types_output_file`, `zod_output_file`, and `valibot_output_file` auto-derive from the `output_file` directory — set `output_file` and the others follow. Override individually if needed.

Without `output_file` (a project with only typed controllers or typed channels), the shared types file holds only what the routes and typed channels files use: the aliases their arguments, results and payloads reach, and the channel types. It is written to `types_output_file` (`assets/js/ash_types.ts` unless set), and the routes and channels files import from it and re-export it. When they use no shared name, no types file is written and they neither import nor re-export one. The Zod and Valibot files then hold the route schemas and the named schemas of custom types that reach no resource or embedded resource, and no resource schemas: route arguments are plain data, so nothing uses them (set `output_file` to get them).

## Quick Reference

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `manifest` | `module` | — (**required**) | App-wide manifest module (`use AshTypescript.Manifest`); codegen and runtime raise if unset |
| `output_file` | `string \| nil` | `nil` | Path for the RPC functions file; when unset, RPC file generation is skipped (the installer sets `"assets/js/ash_rpc.ts"`) |
| `types_output_file` | `string \| nil` | `nil` | Path for shared types file (auto-derives from `output_file` dir as `ash_types.ts`) |
| `zod_output_file` | `string \| nil` | `nil` | Path for shared Zod schemas file (auto-derives from `output_file` dir as `ash_zod.ts`) |
| `valibot_output_file` | `string \| nil` | `nil` | Path for shared Valibot schemas file (auto-derives from `output_file` dir as `ash_valibot.ts`) |
| `run_endpoint` | `string \| {:runtime_expr, string}` | `"/rpc/run"` | URL the generated client calls to run RPC actions (client-side only; the server route is wherever your router mounts it) |
| `validate_endpoint` | `string \| {:runtime_expr, string}` | `"/rpc/validate"` | URL the generated client calls to validate RPC requests (client-side only, like `run_endpoint`) |
| `output_field_formatter` | `:camel_case \| :pascal_case \| :snake_case \| {module, function} \| {module, function, args}` | `:camel_case` | How field names are formatted for the client, in responses and generated types. Request keys must match these names exactly (compile-time, see [Manifest Module](#manifest-module-required)) |
| `require_tenant_parameters` | `boolean` | `false` | Make `tenant` a required parameter of the generated functions of multitenant resources (TypeScript only; the server doesn't check it) |
| `generate_zod_schemas` | `boolean` | `false` | Whether to generate Zod validation schemas |
| `zod_import_path` | `string` | `"zod"` | Import path for Zod library |
| `zod_schema_suffix` | `string` | `"ZodSchema"` | Suffix for generated Zod schema names, including the named schemas of aliased map-like types and NewTypes (`MoneyZodSchema`) |
| `generate_valibot_schemas` | `boolean` | `false` | Whether to generate Valibot validation schemas |
| `valibot_import_path` | `string` | `"valibot"` | Import path for Valibot library |
| `valibot_schema_suffix` | `string` | `"ValibotSchema"` | Suffix for generated Valibot schema names, including the named schemas of aliased map-like types and NewTypes (`MoneyValibotSchema`) |
| `generate_validation_functions` | `boolean` | `false` | Whether to generate form validation functions |
| `generate_phx_channel_rpc_actions` | `boolean` | `false` | Whether to generate Phoenix channel-based RPC functions |
| `phoenix_import_path` | `string` | `"phoenix"` | Import path for Phoenix library |
| `import_into_generated` | `list(map)` | `[]` | Imports (`%{import_name: "RpcHooks", file: "assets/js/rpcHooks.ts"}`, `file` relative to the project root) added as `import * as` lines to the types, RPC and routes files, for hook modules and custom types |
| `zod_import_into_generated` | `list` | `[]` | Extra imports for the generated Zod schema file |
| `valibot_import_into_generated` | `list` | `[]` | Extra imports for the generated Valibot schema file |
| `untyped_map_type` | `string` | `"Record<string, any>"` | TypeScript type for untyped maps |
| `warn_on_missing_rpc_config` | `boolean` | `true` | Warn about resources with extension not in RPC config |
| `warn_on_non_rpc_references` | `boolean` | `true` | Warn about non-RPC resources referenced by RPC resources |
| `warn_on_non_public_publications` | `boolean` | `true` | Warn about typed channel publications not marked `public?: true` |
| `warn_on_unlisted_typed_modules` | `boolean` | `true` | Warn at codegen about typed controllers/channels not listed in the manifest |
| `enable_namespace_files` | `boolean` | `false` | Write a re-export file per RPC namespace (see [Namespace Files](../features/developer-experience.md#namespace-files)) |
| `namespace_output_dir` | `string \| nil` | `nil` | Directory for RPC namespace files (defaults to `output_file` dir) |
| `typed_channels_output_file` | `string \| nil` | `nil` | Output file for typed channel functions (when `nil`, no functions file is written; the channel types still go into `ash_types.ts`) |
| `router` | `module \| nil` | `nil` | Phoenix router module for path introspection |
| `routes_output_file` | `string` | Auto-derived as `ash_routes.ts` in the `output_file` dir, or `assets/js/ash_routes.ts` when `output_file` is unset | Output file path for generated route helpers |
| `typed_controller_mode` | `:full \| :paths_only` | `:full` | Generation mode: `:full` generates path helpers + fetch functions, `:paths_only` no fetch functions or input types (result types and schemas stay). Read when the manifest module compiles too (a fetch function's name is only checked when it's generated), and changing it recompiles the manifest |
| `typed_controller_path_params_style` | `:object \| :args` | `:object` | Path parameter style in generated functions |
| `typed_controller_base_path` | `string \| {:runtime_expr, string}` | `""` | Base URL prefix for all generated route URLs |
| `enable_controller_namespace_files` | `boolean` | `false` | Generate separate files for namespaced controller routes |
| `controller_namespace_output_dir` | `string \| nil` | `nil` | Directory for controller namespace files (defaults to `routes_output_file` dir) |
| `typed_controller_before_request_hook` | `string \| nil` | `nil` | Function called before typed controller requests |
| `typed_controller_after_request_hook` | `string \| nil` | `nil` | Function called after typed controller requests |
| `typed_controller_hook_context_type` | `string` | `"Record<string, any>"` | TypeScript type for typed controller hook context |
| `typed_controller_import_into_generated` | `list(map)` | `[]` | Custom imports for generated routes file |
| `typed_controller_error_handler` | `mfa \| module \| nil` | `nil` | Custom error transformation handler |
| `typed_controller_show_raised_errors` | `boolean` | `false` | Send the messages of exceptions, including what a handler returned instead of a conn. For development only |
| `always_regenerate` | `boolean` | `false` | With `--dev --check` (dev plug), write files directly instead of raising `PendingCodegen` |
| `not_found_error?` | `boolean` | `true` | Global default: `true` returns error on not found, `false` returns null (compile-time) |
| `add_ash_internals_to_jsdoc` | `boolean` | `false` | Show Ash resource/action details in JSDoc |
| `source_path_prefix` | `string \| nil` | `nil` | Prefix for source file paths (monorepos) |
| `manifest_file` | `string \| nil` | `nil` | Path to generate Markdown manifest |
| `add_ash_internals_to_manifest` | `boolean` | `false` | Show Ash details in manifest |
| `json_manifest_file` | `string \| nil` | `nil` | Path to generate a machine-readable JSON manifest for third-party integrations (see [JSON Manifest](../features/developer-experience.md#json-manifest)) |
| `json_manifest_filename_format` | `:relative \| :absolute \| :basename` | `:relative` | Format of the `filename` field in JSON manifest `files` entries |

## Lifecycle Hook Configuration

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `rpc_action_before_request_hook` | `string \| nil` | `nil` | Function called before RPC action requests |
| `rpc_action_after_request_hook` | `string \| nil` | `nil` | Function called after RPC action requests |
| `rpc_validation_before_request_hook` | `string \| nil` | `nil` | Function called before validation requests |
| `rpc_validation_after_request_hook` | `string \| nil` | `nil` | Function called after validation requests |
| `rpc_action_hook_context_type` | `string` | `"Record<string, any>"` | TypeScript type for action hook context |
| `rpc_validation_hook_context_type` | `string` | `"Record<string, any>"` | TypeScript type for validation hook context |
| `rpc_action_before_channel_push_hook` | `string \| nil` | `nil` | Function called before channel push for actions |
| `rpc_action_after_channel_response_hook` | `string \| nil` | `nil` | Function called after channel response for actions |
| `rpc_validation_before_channel_push_hook` | `string \| nil` | `nil` | Function called before channel push for validations |
| `rpc_validation_after_channel_response_hook` | `string \| nil` | `nil` | Function called after channel response for validations |
| `rpc_action_channel_hook_context_type` | `string` | `"Record<string, any>"` | TypeScript type for channel action hook context |
| `rpc_validation_channel_hook_context_type` | `string` | `"Record<string, any>"` | TypeScript type for channel validation hook context |
| `typed_controller_before_request_hook` | `string \| nil` | `nil` | Function called before typed controller requests |
| `typed_controller_after_request_hook` | `string \| nil` | `nil` | Function called after typed controller requests |
| `typed_controller_hook_context_type` | `string` | `"Record<string, any>"` | TypeScript type for typed controller hook context |

See [Lifecycle Hooks](../features/lifecycle-hooks.md) and [Typed Controllers](../guides/typed-controllers.md#lifecycle-hooks) for complete documentation.

## Manifest Module (Required)

AshTypescript builds a single, app-wide `Ash.Info.Manifest` at compile time — the source of truth that both codegen and the runtime RPC pipeline read from. This manifest lives in a small module you declare in your app, registered via the `manifest` config key. Codegen and the pipeline **raise** if `manifest` is not configured.

```elixir
# lib/my_app/ash_typescript_manifest.ex
defmodule MyApp.AshTypescriptManifest do
  use AshTypescript.Manifest, otp_app: :my_app
end

# config/config.exs
config :ash_typescript, manifest: MyApp.AshTypescriptManifest
```

By default the module walks `Ash.Info.domains(otp_app)` to find every domain with a `typescript_rpc` block, merges them into one spec, and verifies the RPC configuration at compile time. Editing a resource or domain recompiles the manifest automatically, so incremental codegen never goes stale.

`output_field_formatter` and the global `not_found_error?` are baked into the manifest when it compiles. The manifest tracks them with `Application.compile_env/3`, so editing them in `config/config.exs` or the environment config files recompiles it. Changing them at runtime has no effect (`Application.put_env/3`), and a different value in `config/runtime.exs` is ignored under Mix and stops a release from booting (Elixir's compile-env check). To run with another formatter in a test, see [Testing with another formatter](../advanced/field-name-mapping.md#testing-with-another-formatter).

There is no input formatter: request keys must be the client names `output_field_formatter` produces (see [Automatic Field Formatting](../advanced/field-name-mapping.md#automatic-field-formatting)). `config :ash_typescript, input_field_formatter: ...` isn't read; compiling the manifest warns while it is set.

An RPC endpoint runs with a profile. `AshTypescript.RpcProfile` is the default one, the `AshRpc.Profile` that points the `AshRpc` runtime at this manifest. Use it with `AshRpc.Plug.run/2` / `AshRpc.Plug.validate/2` in your controller, `use AshRpc.Channel, profile: AshTypescript.RpcProfile` in a channel, or `AshRpc.run_action/4` / `AshRpc.validate_action/4` directly.

### Your own profile

The settings of an RPC endpoint, such as how much detail its errors carry, are callbacks of its profile. To change one, define a profile with `use AshTypescript.RpcProfile`. It behaves like `AshTypescript.RpcProfile` in every callback you don't override, and an override can call `super`. The installer creates this one, which sends error details only in development (see [Showing Error Details in Development](../guides/error-handling.md#showing-error-details-in-development)):

```elixir
# lib/my_app/rpc_profile.ex
defmodule MyApp.RpcProfile do
  use AshTypescript.RpcProfile

  # Only on in config/dev.exs
  @debug_errors? Application.compile_env(:my_app, :rpc_debug_errors?, false)

  @impl AshRpc.Profile
  def show_error_details?, do: @debug_errors?

  @impl AshRpc.Profile
  def show_policy_breakdowns?, do: @debug_errors?

  @impl AshRpc.Profile
  def show_raised_errors?, do: @debug_errors?
end

# config/dev.exs
config :my_app, rpc_debug_errors?: true
```

Name it on the manifest module, where `AshTypescript.run_typed_query/4` finds it, and pass it in place of `AshTypescript.RpcProfile` to `AshRpc.Plug`, `AshRpc.Channel` and `AshRpc.run_action/4`:

```elixir
use AshTypescript.Manifest, otp_app: :my_app, rpc_profile: MyApp.RpcProfile
```

An app can have several profiles, for example one for an admin endpoint that shows more. Each controller and channel names the one it runs with, and the manifest module names one for typed queries; `run_typed_query/4`'s `profile:` option overrides the manifest's. The callbacks are documented in `AshRpc.Profile`. `config :ash_typescript, policies: ...` isn't read; compiling the manifest warns while it is set.

### Typed controllers and typed channels

Typed controller and typed channel modules are listed on the manifest module. These options are the only source: the manifest stores the routes of every listed controller and the declared events of every listed channel, and codegen and the runtime read them from there.

```elixir
defmodule MyApp.AshTypescriptManifest do
  use AshTypescript.Manifest,
    otp_app: :my_app,
    typed_controllers: [MyAppWeb.Session],
    typed_channels: [MyAppWeb.OrgChannel]
end
```

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `typed_controllers` | `list(module)` | `[]` | Modules using `AshTypescript.TypedController` |
| `typed_channels` | `list(module)` | `[]` | Modules using `AshTypescript.TypedChannel` |

- Editing either list recompiles the manifest, because the lists are its source. Editing a listed module recompiles it too.
- The manifest depends on the listed modules at compile time, so they must not read the manifest at compile time.
- In an umbrella app, the manifest module must live in an app that compiles after the listed modules (usually the web app).
- Codegen generates nothing for a typed controller or channel that isn't listed, and warns about it (see [Unlisted Typed Module Warning](#unlisted-typed-module-warning)). At runtime, an unlisted typed controller answers every request with a 500, and an unlisted typed channel pushes its payloads unformatted and logs a warning.
- `config :ash_typescript, typed_controllers: ...` and `typed_channels: ...` aren't read. Compiling the manifest warns while either key is set.

### Custom types

Custom types AshTypescript can't type by itself are declared in the manifest module's `custom_types` section: a `scalar` maps a single-value type to TypeScript and validation schemas (`ts_type`, `zod` and `valibot` replace the generated ones), a `map` declares the fields of a map-like type. `ts_alias` exports a type's TypeScript under that name, and a `map` entry without fields opts an `Ash.Type.NewType` with fields (an `Ash.TypedStruct`, …) into an alias. See [Custom Types](../advanced/custom-types.md) and the [Manifest DSL reference](../dsls/DSL-AshTypescript.Manifest.md).

```elixir
defmodule MyApp.AshTypescriptManifest do
  use AshTypescript.Manifest, otp_app: :my_app

  custom_types do
    scalar SomeLib.ObjectId, :string
    scalar SomeLib.Email, :string, ts_alias: "Email"

    map SomeLib.ColorPalette do
      field :primary, :string, allow_nil?: false
      field :accent, :string
    end

    map MyApp.Types.Address, ts_alias: "Address"
  end
end
```

`config :ash_typescript, type_mapping_overrides: ...`, `zod_mapping_overrides: ...` and `valibot_mapping_overrides: ...` aren't read. Compiling the manifest warns while one is set (see the [upgrade guide](../upgrading/upgrading-to-0.20.md#mapping-overrides-move-to-custom_types)).

For scoped manifests — e.g. building from a freshly-defined domain in a test — pass an explicit `domains:` list. The manifest is then built from exactly those domains instead of walking `Ash.Info.domains(otp_app)`, and codegen generates exactly those domains, whatever the app's `:ash_domains` are. It declares its own `custom_types`:

```elixir
defmodule MyTest.ScopedManifest do
  use AshTypescript.Manifest,
    otp_app: :my_app,
    domains: [MyTest.InlineDomain]
end
```

> The `mix igniter.install ash_typescript` installer creates this module and sets the config automatically. You only need to do this by hand for manual installs or when upgrading a project that predates the manifest module.

## Domain Configuration

Configure RPC actions and typed queries in your domain modules:

```elixir
defmodule MyApp.Domain do
  use Ash.Domain, extensions: [AshTypescript.Rpc]

  typescript_rpc do
    resource MyApp.Todo do
      # Standard CRUD actions
      rpc_action :list_todos, :read
      rpc_action :get_todo, :get
      rpc_action :create_todo, :create
      rpc_action :update_todo, :update
      rpc_action :destroy_todo, :destroy

      # RPC action options
      rpc_action :list_limited, :read, allowed_loads: [:user]
      rpc_action :list_no_filter, :read, enable_filter?: false
      rpc_action :list_no_sort, :read, enable_sort?: false

      # Typed queries for SSR
      typed_query :dashboard_todos, :read do
        ts_result_type_name "DashboardTodo"
        ts_fields_const_name "dashboardTodoFields"
        fields [:id, :title, :priority, %{user: [:name]}]
      end
    end
  end
end
```

## RPC Action Options

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `allowed_loads` | `list(atom \| keyword)` | `nil` | Whitelist of loadable fields |
| `denied_loads` | `list(atom \| keyword)` | `nil` | Blacklist of loadable fields |
| `enable_filter?` | `boolean` | `true` | Enable client-side filtering |
| `enable_sort?` | `boolean` | `true` | Enable client-side sorting |
| `get?` | `boolean` | `false` | Return single record |
| `get_by` | `list(atom)` | `[]` | Fields for single-record lookup |
| `not_found_error?` | `boolean` | `nil` | Override global not_found_error? |
| `identities` | `list(atom)` | `[:_primary_key]` | Allowed identity lookups |
| `show_metadata` | `list(atom) \| boolean \| nil` | `nil` | Metadata fields to expose (`nil` or `true` all, `false` or `[]` none) |
| `metadata_field_names` | `keyword` | `[]` | Metadata field name mappings |

See [RPC Action Options](../features/rpc-action-options.md) for complete documentation.

## Dynamic RPC Endpoints

For separate frontend projects, use runtime expressions:

```elixir
config :ash_typescript,
  # Environment variables
  run_endpoint: {:runtime_expr, "process.env.RPC_RUN_ENDPOINT || '/rpc/run'"},

  # Vite environment variables
  # run_endpoint: {:runtime_expr, "import.meta.env.VITE_RPC_RUN_ENDPOINT || '/rpc/run'"},

  # Custom functions
  # run_endpoint: {:runtime_expr, "MyAppConfig.getRunEndpoint()"}
```

`validate_endpoint` takes the same forms; unset, it stays `"/rpc/validate"`.

Both keys are client-side only: they set the URL the generated client calls, not where the server listens. The server routes are wherever your router mounts them (the installer always writes `/rpc/run` and `/rpc/validate`), so moving them means editing the router too.

## RPC Resource Warnings

AshTypescript provides compile-time warnings for configuration issues:

### Missing RPC Configuration Warning

Appears when resources have `AshTypescript.Resource` extension but are not in any `typescript_rpc` block.

### Non-RPC References Warning

Appears when RPC resources reference other resources that are not configured as RPC resources.

**To disable warnings:**

```elixir
config :ash_typescript,
  warn_on_missing_rpc_config: false,
  warn_on_non_rpc_references: false
```

## Typed Channel Warnings

During typed channel verification, AshTypescript warns about publications that aren't marked public. The warning is toggleable (default `true`), mirroring the RPC resource warnings.

### Non-Public Publication Warning

Appears when a publication referenced by a `typed_channel` is not marked `public?: true`.

**To disable the warning:**

```elixir
config :ash_typescript,
  warn_on_non_public_publications: false
```

A publication without `returns` is a compile error when the manifest compiles (see
the typed channels guide). `config :ash_typescript, warn_on_missing_channel_returns: ...`
isn't read; compiling the manifest warns while it is set.

## Unlisted Typed Module Warning

`mix ash_typescript.codegen` warns about each module of your app that uses `AshTypescript.TypedController` or `AshTypescript.TypedChannel` and declares routes or publications, but isn't in the manifest module's `typed_controllers:` / `typed_channels:` option. Codegen generates nothing for such a module. Add it to the option and recompile.

**To disable the warning:**

```elixir
config :ash_typescript, warn_on_unlisted_typed_modules: false
```

## Always Regenerate Mode

By default, `mix ash_typescript.codegen --check` compares the generated output against existing files and raises `Ash.Error.Framework.PendingCodegen` if they differ. This is useful for CI but in development—especially when using `AshPhoenix.Plug.CheckCodegenStatus`—you may want to skip the diff check and always write the generated files.

```elixir
# config/dev.exs
config :ash_typescript, always_regenerate: true
```

When enabled, `--dev --check` (which `AshPhoenix.Plug.CheckCodegenStatus` passes automatically in development) writes files directly instead of comparing, so the `PendingCodegen` error page is never shown during development. Plain `--check` without `--dev` (the CI invocation) still raises regardless of this setting.

## Typed Channel Configuration

Configure typed channels to generate TypeScript event subscription helpers from Ash PubSub publications. Code is generated for the channels listed in the manifest module's `typed_channels:` option (see [Typed controllers and typed channels](#typed-controllers-and-typed-channels)). The channel functions file is written when `typed_channels_output_file` is set; the channel types are added to the types file either way.

```elixir
config :ash_typescript,
  typed_channels_output_file: "assets/js/ash_typed_channels.ts"
```

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `typed_channels_output_file` | `string \| nil` | `nil` | Output file for channel functions (when `nil`, no functions file is written; the channel types still go into `ash_types.ts`) |

Channel types (branded types, payload aliases, event maps) are appended to the shared types file (`ash_types.ts`), which is generated without `output_file` too (see [Multi-File Output](#multi-file-output)). Channel functions (factory, subscription helpers) go into `typed_channels_output_file` and import their types from `ash_types.ts`.

See [Typed Channels](../guides/typed-channels.md) for complete documentation.

## Typed Controller Configuration

Configure typed controllers to generate TypeScript path helpers and typed fetch functions for Phoenix controller routes. Route generation runs for the controllers listed in the manifest module's `typed_controllers:` option (see [Typed controllers and typed channels](#typed-controllers-and-typed-channels)); `router` is required for path introspection, and `routes_output_file` auto-derives as `ash_routes.ts` in the `output_file` directory when not set explicitly.

```elixir
config :ash_typescript,
  # Phoenix router for path introspection
  router: MyAppWeb.Router,

  # Output file for generated route helpers
  routes_output_file: "assets/js/routes.ts",

  # Generation mode (optional)
  typed_controller_mode: :full,              # :full (default) or :paths_only
  typed_controller_path_params_style: :object, # :object (default) or :args
  typed_controller_base_path: "",            # Base URL prefix (string or {:runtime_expr, "..."})

  # Namespace files (optional)
  enable_controller_namespace_files: false,  # Generate separate files per namespace
  controller_namespace_output_dir: nil,      # Directory for namespace files (defaults to routes_output_file dir)

  # Lifecycle hooks (optional)
  typed_controller_before_request_hook: "RouteHooks.beforeRequest",
  typed_controller_after_request_hook: "RouteHooks.afterRequest",
  typed_controller_hook_context_type: "RouteHooks.RouteHookContext",
  typed_controller_import_into_generated: [
    %{import_name: "RouteHooks", file: "assets/js/routeHooks.ts"}
  ],

  # Error handling (optional)
  typed_controller_error_handler: {MyApp.ErrorHandler, :handle, []},
  typed_controller_show_raised_errors: false  # true only in dev
```

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `router` | `module` | `nil` | Phoenix router for path introspection |
| `routes_output_file` | `string` | Auto-derived as `ash_routes.ts` in the `output_file` dir, or `assets/js/ash_routes.ts` when `output_file` is unset | Output file path for route helpers |
| `typed_controller_mode` | `:full \| :paths_only` | `:full` | `:full` generates path helpers + fetch functions; `:paths_only` no fetch functions or input types (result types and schemas stay) |
| `typed_controller_path_params_style` | `:object \| :args` | `:object` | Path parameter style in generated TypeScript |
| `typed_controller_base_path` | `string \| {:runtime_expr, string}` | `""` | Base URL prefix for all generated route URLs |
| `enable_controller_namespace_files` | `boolean` | `false` | Generate separate files for namespaced routes |
| `controller_namespace_output_dir` | `string \| nil` | `nil` | Directory for namespace files (defaults to `routes_output_file` dir) |
| `typed_controller_before_request_hook` | `string \| nil` | `nil` | Function called before typed controller requests |
| `typed_controller_after_request_hook` | `string \| nil` | `nil` | Function called after typed controller requests |
| `typed_controller_hook_context_type` | `string` | `"Record<string, any>"` | TypeScript type for hook context |
| `typed_controller_import_into_generated` | `list(map)` | `[]` | Custom imports (`%{import_name: "Name", file: "assets/js/path.ts"}`) |
| `typed_controller_error_handler` | `mfa \| module \| nil` | `nil` | Custom error transformation handler |
| `typed_controller_show_raised_errors` | `boolean` | `false` | Send the messages of exceptions, including what a handler returned instead of a conn. For development only |

See [Typed Controllers](../guides/typed-controllers.md) for complete documentation.

## Detailed Documentation

For in-depth configuration guides, see:

- [Custom Types](../advanced/custom-types.md) - Custom Ash types with TypeScript integration
- [Field Name Mapping](../advanced/field-name-mapping.md) - Mapping invalid field names
- [Developer Experience](../features/developer-experience.md) - Namespaces, JSDoc, and manifest generation
- [Lifecycle Hooks](../features/lifecycle-hooks.md) - HTTP and channel lifecycle hooks
- [Phoenix Channels](../features/phoenix-channels.md) - Channel-based RPC configuration
- [Typed Channels](../guides/typed-channels.md) - Typed event subscriptions from PubSub
- [Multitenancy](../features/multitenancy.md) - Tenant parameter configuration
- [Form Validation](../guides/form-validation.md) - Zod and Valibot schema configuration
- [Typed Controllers](../guides/typed-controllers.md) - Controller route helpers

## See Also

- [Installation](../getting-started/installation.md) - Initial setup
- [Mix Tasks Reference](mix-tasks.md) - Code generation commands
- [Troubleshooting Reference](troubleshooting.md) - Common problems and solutions
