<!--
SPDX-FileCopyrightText: 2025 Torkild G. Kjevik

SPDX-License-Identifier: MIT
-->

# AshTypescript Architecture Changelog

Key architectural decisions and their reasoning for AI assistant context.

## 2026-12: RPC Settings Live in the Profile, Safe by Default

**Status**: built 2027-01-02, against ash_rpc 0.5.0. ash_typescript 0.21.0 requires `~> 0.5.0`.
**Change**: What RPC errors reveal, and how crashes are handled, is set in one place, the `AshRpc.Profile` an endpoint runs with. An app can have several. The defaults send no more than the client needs; an app loosens them for local development. Crashes over HTTP answer 500.
**Why**: Settings were split between app config (`policies`), the domain DSL and the profile, and an app that needed one other callback had to delegate all the rest by hand. `show_error_details?/0` sent developer text by default. `AshRpc.Plug` answered 200 for a crash, where 0.19 let Phoenix answer 500, so an app had to write its own profile and controller code to keep its 500s.
**Decisions, ash_rpc 0.4.0** (⚠️ **breaking**):
- **`rescue_exceptions?/0` stays `true`.** `false` gives up the `errorId` over HTTP and kills a channel process without a reply. It stays available to apps that handle exceptions themselves.
- **`AshRpc.Plug` answers a caught exception with `Plug.Exception.status/1`**: 500, unless the exception declares another status. The body is the same safe failure map with its `errorId`, and the exception is still reraised. Failures an action returns, `{:error, "boom"}` included, still answer 200.
- **The crash log of channels and `run_action/4` carries `crash_reason`**, since nothing is reraised there for error reporters to see.
- **`show_error_details?/0` defaults to `false`**, also for a profile that doesn't define it, and `false` removes `details.hint` too. `details.allowedFields` stays: the generated client already has those names.
**Decisions, ash_rpc 0.5.0** (⚠️ **breaking**):
- **`show_raised_errors?/1` becomes `show_raised_errors?/0`**, set for the whole profile. Who may see internals depends on the user or the endpoint, which has its own profile, not on the domain. Per domain it also missed crashes: Ash reraises an exception out of the action, and ash_rpc then asked with a `nil` domain.
- **It applies only to errors whose details are otherwise withheld**: unknown errors (crashes, `{:error, "boom"}`), exceptions without an `AshRpc.Error` impl, and exceptions whose impl raises. Before, it replaced the `type` and `vars` of every exception, so a policy failure was `"forbidden"` in production and `"policy"` in development, and client code that checks `type` behaved differently in the two.
- **An exception an action raises is handled with the request's domain**, resource and Ash context, as a returned error is: `error_handler/1` and `handle_rpc_error/2` see it. An exception raised while the request is parsed still has a `nil` domain.
**Decisions, ash_typescript 0.21.0** (⚠️ **breaking**):
- **`rpc_profile:` on `use AshTypescript.Manifest`** names the profile typed queries run with; a controller or channel names its own. It is stored as an atom, without a compile-time dependency, and is the default for `run_typed_query/4`; without it, `AshTypescript.RpcProfile` is used.
- **`config :ash_typescript, policies:` is no longer read**, and setting it warns at compile time. A forgotten key fails safe: forbidden errors say `"forbidden"`.
- **The installer generates `MyApp.RpcProfile`** with one switch, `config :my_app, rpc_debug_errors?: true` in `dev.exs`, behind `show_error_details?/0`, `show_policy_breakdowns?/0` and `show_raised_errors?/0`. The generated manifest module and RPC controller name it. An existing profile is used as it is, without the switch, and an existing manifest module is left alone with a notice that says what to add.
- **The domain option `show_raised_errors?` is removed**; the profile callback replaces it. The domain option `error_handler` stays, since translating or redacting one domain's errors is useful in production.
- **The generated client returns the errors in a non-2xx body** when the body is an RPC failure (`success: false` with `errors`), else `network_error`. Clients generated before this show `network_error` for a crash, which is accepted.
- **`afterRequest` hooks get that parsed failure body too**, for actions and validations, and `null` for any other non-2xx response (a proxy's HTML page, a CSRF 403), so `null` means the server sent no RPC response. `null` for every non-2xx would drop the `errorId` that hooks got in 0.20, when a crash was answered with 200. A hook that took `null` to mean any non-2xx checks `response.ok` instead. The body is parsed from a clone, so a hook can still read `response` itself.
- **Typed controllers keep their config keys** (`typed_controller_error_handler`, `typed_controller_show_raised_errors`): a profile is about RPC endpoints and knows no routes. Two fixes: a 500 (or higher) is reraised after its response is sent, and a cast that fails with an exception sends "is invalid" instead of the exception's text unless `typed_controller_show_raised_errors` is on. The reraised exception is no longer logged by the request handler, since whatever catches it logs it. A handler that doesn't return a conn raises too, so error reporting sees that bug as well.
- **Existing apps migrate with an upgrade guide** (upgrading-to-0.21), not an Igniter task. It covers the dev switch, `policies`, the domain option `show_raised_errors?`, the 500s and `afterRequest`.
**Rejected**: config keys for every setting (a second place that a custom profile silently overrides); requiring every app to write a profile (the defaults are enough for most); one mechanism shared by RPC and typed controllers.
**Key Files**: in ash_rpc, the modules `AshRpc`, `AshRpc.Profile`, `AshRpc.Plug` and `AshRpc.Errors`; here `lib/ash_typescript/rpc_profile.ex`, `lib/ash_typescript/manifest.ex`, `lib/ash_typescript/manifest/custom.ex` (`rpc_profile/1`), `lib/ash_typescript/rpc/codegen/typescript_static.ex` (`readRpcFailure`), `lib/ash_typescript/typed_controller/request_handler.ex`, `lib/mix/tasks/ash_typescript.install.ex`, `documentation/upgrading/upgrading-to-0.21.md`, `test/ts/runRpcRequestTests.ts`

## 2026-12: The Manifest Is the Only Source of Domains

**Change**: `BuildManifest` stores the domains it built the manifest from (the manifest module's `domains:`, else `Ash.Info.domains(otp_app)`) under `custom.ash_typescript.domains`, read through `AshTypescript.Manifest.Custom.domains/1`. Codegen (`Orchestrator`, `TypeDiscovery`, `RpcConfigCollector`) and the manifest verifiers read domains from there; nothing else calls `Ash.Info.domains/1`.
**Why**: Codegen still walked `Ash.Info.domains(otp_app)` in seven places. A manifest built with `domains:` (the merged multi-app manifest of the 2026-08 entry) got its RPC functions but no resource schemas or filter types when its domains weren't the app's, and codegen crashed ("resource … not found in resource_lookup") when the app had other domains.
**Decisions**:
- **`otp_app` is not a codegen scope.** `Orchestrator.generate/2` keeps it only to name the app whose modules the unlisted-typed-module warning scans; `TypeDiscovery` functions take a domain list.
- **Resource `type_name` uniqueness is a manifest verifier** (`AshTypescript.Manifest.Verifiers.VerifyUniqueTypeNames`), over the manifest's resources and embedded resources. The resource verifier it replaces walked the otp_app's domains, and a resource verifier can't read the manifest, which depends on the resources.
- **Guarded**: `test/ash_typescript/manifest_domains_source_guard_test.exs` fails on any `Ash.Info.domains` call in `lib/` outside `BuildManifest`.
**Key Files**: `lib/ash_typescript/manifest/transformers/build_manifest.ex`, `lib/ash_typescript/manifest/custom.ex` (`domains/1`), `lib/ash_typescript/codegen/type_discovery.ex`, `lib/ash_typescript/manifest/verifiers/verify_unique_type_names.ex`

## 2026-11: Runtime Tests Live in ash_rpc

**Change**: ash_typescript's copies of the runtime tests are gone: about 4,000 tests became about 2,800. What stays tests what ash_typescript owns: codegen, the manifest and its verifiers, `RpcMappingSource` and `RpcProfile`, the DSL → `%AshRpc.Entrypoint{}` conversion, typed queries, typed controllers and channels, and the agreement between the generated client and the runtime.
**Why**: The runtime tests stayed behind when the runtime moved (2026-10), and ash_rpc's suite was ported from them. Keeping both doubled the work of every runtime change, and the copies called ash_rpc internals with atom names, so they couldn't reach anything ash_typescript owns.
**Decisions**:
- **ash_rpc's suite covers the runtime by itself.** Before anything was deleted, the known gaps were ported to ash_rpc and a line-coverage comparison showed no ash_rpc line reached only by ash_typescript's suite.
- **A test is deleted only when all three hold**: the ash_rpc test it duplicates asserts the same behaviour (checked at delete time, not by name); the coverage comparison is still clean; and ash_typescript's own `lib/` coverage doesn't drop. A line that loses coverage marks a test of ash_typescript code, which is converted, not deleted.
- **Config is checked on the decoration and the entrypoint**, not through `run_action` round trips (`rpc_mapping_source_test.exs`). Round trips stay only where the round trip is the point: the exhaustive input test, the `read_action` regression, the mapped-name round trips (the pascal-case `redecorate/2` test among them), the global `not_found_error?` config and the `{M, F, A}` error handler.
- **The cleanup only removes.** Making the generated-client agreement checks stronger is separate work, except that `ts_runtime_validation_test.exs` now forwards `filter`, `sort` and `page` and runs every call of the shouldPass files it lists.
- **Behaviour that looks wrong in a ported test is reported, not pinned.**
**Key Files**: `test/ash_typescript/rpc_mapping_source_test.exs`, `test/ash_typescript/rpc/ts_runtime_validation_test.exs`, `test/support/ts_action_call_extractor.ex`, `agent-docs/features/rpc-integration.md` (Integration Tests)

## 2026-11: Generated Selection Agreement

**Change**: A test that checks the generated field-selection types accept exactly the selections ash_rpc accepts, with the cases generated from the manifest instead of written by hand.
**Why**: Line coverage and hand-written `shouldPass`/`shouldFail` samples miss combinations nobody wrote. After the ash_rpc `741a855` bump, the types still accepted calculations under typed-map fields and in an aggregate's union member, which the runtime rejects as `invalid_field_selection`. Every line involved was covered.
**Decisions**:
- **Field selection only in the first pass.** Each probe is checked as `[...] satisfies XFields`, the constraint every RPC function puts on `fields`, so no inputs, identities, `getBy` or pages are generated. Filters, sorts and calculation argument values need generated values and the `Config` types; they are a later step on the same harness.
- **The runtime decides, the generator only enumerates.** `AshTypescript.Test.SelectionAgreement` walks each rpc_action's selection space in the manifest and emits single-path probes in client names; `Pipeline.parse_request/3` classifies them, so the rules are not copied into the generator.
- **`tsc` gives the types' verdict per probe.** Every probe is one line of the gitignored `test/ts/agreement/probes.ts`, and each `tsc` error line names its probe. (The first design put rejected probes under `@ts-expect-error`. That only checks single probes, and the first run found over 3,000 disagreements in six categories, so the verdicts are read in Elixir and judged by rules.)
- **Disagreements are judged by rules, one per category.** `known_bugs/0` (each names whether its fix belongs in the types or in ash_rpc) only shrinks: a rule explaining no disagreement fails the check, so a fix removes its rule. `intended_differences/0` holds deliberate differences, and only where the types are stricter than the runtime, the harmless direction. `stated_exceptions/0` names the few deliberate exceptions where the types are looser (`fields: []`, since a `Fields` type is an array). An unexplained disagreement and a probe two rules explain fail too. `mix test.agreement` runs it, in `mix check`.
- **A breadth guard.** `selection_agreement_test.exs` asserts the probes reach every kind of position, so fixture changes can't silently shrink what is checked.
- **End-to-end execution is separate work.** A real server with Postgres and the generated client checks response agreement and data-layer behaviour. It is decided on its own.
**First run** (31,960 probes over 75 rpc_action groups, 3,522 disagreeing; `parse_request` 0.5 s, `tsc` 8 s): known bugs `empty_nested_list` (types accept `[]`), `defaulted_calculation_args` (`args: {}` on all-defaulted arguments, ash_rpc), `loads_under_aggregate_values`, `loads_under_typed_values`, `restricted_union_member_typed_fields`; intended difference `bare_complex_typed_fields` (the types require nested selection of a typed value's complex field, the runtime also takes it bare).
**Out of scope**: `ts_runtime_validation_test.exs`'s file list is kept by hand. (It forwards `filter`, `sort` and `page` since 2026-11-30, and runs every call of each file outside comments: the extractor substitutes the file's literal `const` bindings and drops `headers: buildCSRFHeaders()`.)
**Key Files**: `test/support/selection_agreement.ex`, `test/ash_typescript/selection_agreement_test.exs`, `test/ts/agreement/tsconfig.json`

## 2026-10: Runtime Extracted to ash_rpc

**Change**: The server-side RPC runtime (pipeline, field selection, input/output formatting, errors, HTTP and channel transports) moved to the separate `ash_rpc` package (`AshRpc.*`). ash_typescript keeps the DSL, the manifest and codegen.
**Why**: The runtime is generic over Ash and doesn't need TypeScript codegen; splitting it gives one runtime contract that ash_typescript plugs into.
**Impact** (⚠️ **breaking**):
- **Plug-in modules**: `AshTypescript.RpcMappingSource` (an `AshRpc.MappingSource`: client names, output formatter and one `%AshRpc.Entrypoint{}` per `rpc_action`, read at decoration) and `AshTypescript.RpcProfile` (an `AshRpc.Profile`: manifest, per-domain error handler, `show_raised_errors?`, policy breakdowns, read per request).
- **Entry points**: `AshRpc.Plug.run/2` / `validate/2`, `AshRpc.run_action/4` / `validate_action/4` (`AshTypescript.RpcProfile` first) and `use AshRpc.Channel, profile: AshTypescript.RpcProfile` replace the old `AshTypescript.Rpc` run/validate functions.
- **Decoration**: the manifest is decorated twice, `custom.ash_rpc` (by `AshRpc.Manifest.Decorator` from `RpcMappingSource`) and `custom.ash_typescript`. Codegen reads every client name from `custom.ash_rpc` through `AshTypescript.Codegen.ClientNames` (no formatter fallback), so generated names equal the names the runtime accepts.
- **Typed queries are server-side only**: `RpcMappingSource.entrypoint/1` returns `nil` for them, so they aren't wire entrypoints; `AshTypescript.run_typed_query/4` runs them with the `entrypoint:` option.
- **`input_field_formatter` removed**: wire request keys must be the `output_field_formatter` client names, matched exactly. A leftover config key warns when the manifest compiles.
**Key Files**: `lib/ash_typescript/rpc_mapping_source.ex`, `lib/ash_typescript/rpc_profile.ex`, `lib/ash_typescript/manifest/transformers/decorate_manifest.ex`, `lib/ash_typescript/codegen/client_names.ex`, `lib/ash_typescript.ex` (`run_typed_query/4`)

## 2026-08: 0.18 Release Hardening

**Change**: Post-migration correctness work landed while preparing 0.18 — compile-dependency wiring for the manifest module, a compile-time unmappable-type verifier, and unification of typed-controller argument semantics with Ash.
**Why**: The manifest migration left three gaps: the manifest module had no compile dependency on domains (stale codegen on incremental compiles), unmappable types degraded to `any` instead of failing loudly, and the TypedController DSL mimicked Ash's `argument` syntax without reusing its semantics.
**Impact**:
- **Manifest compile dependencies**: `AshTypescript.Manifest.handle_opts/1` injects static stubs into the using module — `Application.compile_env(otp_app, :ash_domains, [])` (skipped for scoped `domains:` manifests) plus one `Domain.module_info(:md5)` remote call per domain. Resource edit → domain recompiles → manifest recompiles, so `mix test.codegen` and the dev-time RPC pipeline are never stale. (`__mix_recompile__?/0` was rejected: Mix evaluates it against pre-compile beams, so a module-vsn hash lags one compile behind.)
- **Unmappable types are a compile-time error again**: new `VerifyMappableTypes` manifest verifier walks every reachable type and aggregates all offenders into one `DslError`. The accept-list lives in `TypeMapper.unknown_module_mapping/1` (single source of truth shared with `map_type/3` and `TypeAliases`); `TypeMapper`'s silent `"any"` fallbacks are replaced with a backstop `raise "unsupported type ..."`.
- **Typed-controller arguments follow Ash action-argument semantics end-to-end**: `FoldArgumentConstraints` transformer validates+folds argument constraints against `Ash.Type.constraints/1` at compile time (invalid constraints are now compile errors); the request handler runs `cast_input` → `apply_constraints` → `allow_nil?` recheck; route Zod fields compose through the same shared `SchemaCore.compose_input_field/5` as RPC action inputs.
- **Non-empty string enforcement is constraint-driven**: a string gets an effective `min(1)`/`minLength(1)` iff its folded constraints carry `allow_empty?: false`, via shared `SchemaCore.effective_min_length/2` — applied uniformly, including nested typed-container fields.
- **Scoped-manifest resolution threaded through field processing**: `Custom.resolve_resource/2` plus `manifest` params on `Atomizer`/`FieldSelector`, so verifiers running against an inline test manifest resolve resources correctly.
- **Non-RPC-references warning regained attribution**: each warned module lists its one-hop referencers (`Referenced by: - MyApp.Todo (relationship :thing)`).
- **`otp_app` is no longer a discovery scope (documented, not removed)**: the manifest migration replaced `Ash.Info.domains(otp_app)` discovery with a lookup against the single configured manifest, and `Rpc.find_typed_query/2` — the last holdout still walking `Ash.Info.domains(otp_app)` — was converted too. The `otp_app` argument on `run_action/3`, `validate_action/3`, `run_typed_query/4` and `Pipeline.parse_request/4` is therefore inert for resolution; it is **retained deliberately for API compatibility** and its docs now say so. Consequence: one manifest per BEAM node, so a repo of several Elixir apps cannot yet generate independent clients (all ash_typescript config is single-valued under `:ash_typescript`). The supported multi-app shape today is one *merged* manifest via `use AshTypescript.Manifest, otp_app: :x, domains: [AppA.Domain, AppB.Domain]`. Do not reintroduce partial `otp_app` scoping — an argument that reads like a boundary but only scopes some lookups is worse than one that scopes none. If independent per-app clients are wanted, the scope key should be the manifest module with its own config namespace. (Superseded: the runtime moved to ash_rpc, and `AshRpc.run_action/4`, `AshTypescript.run_typed_query/4` and `AshRpc.Pipeline.parse_request/4` take no `otp_app`.)
**Key Files**: `lib/ash_typescript/manifest.ex` (`handle_opts/1`), `lib/ash_typescript/manifest/verifiers/verify_mappable_types.ex`, `lib/ash_typescript/codegen/type_mapper.ex` (`unknown_module_mapping/1`), `lib/ash_typescript/typed_controller/transformers/fold_argument_constraints.ex`, `lib/ash_typescript/typed_controller/request_handler.ex`, `lib/ash_typescript/codegen/schema_core.ex` (`compose_input_field/5`, `effective_min_length/2`), `lib/ash_typescript/manifest/custom.ex` (`resolve_resource/2`)

## 2026-07: Ash.Info.Manifest as Single Source of Truth

**Change**: Migrated the codegen and runtime pipelines off ad-hoc `Ash.Resource.Info` introspection and onto a unified, precomputed `Ash.Info.Manifest` (Ash core), read through a required per-app manifest module.
**Why**: Runtime spec building walked Spark DSL state on every request and scattered `Ash.Resource.Info` calls across dozens of modules. A single manifest, built once at compile time and decorated with ash_typescript-specific data, gives O(1) map reads, one place for name-mapping/type resolution, and correct multi-domain merging (a resource in several `typescript_rpc` blocks unifies its actions instead of clobbering).
**Impact** (⚠️ **breaking** — requires consumer migration):
- **New required config + module**: every project must declare `config :ash_typescript, manifest: MyApp.AshTypescriptManifest` and define `defmodule MyApp.AshTypescriptManifest do use AshTypescript.Manifest, otp_app: :my_app end`. `AshTypescript.manifest_module/0` raises with setup instructions if unset.
- **Ash floor raised** to `~> 3.27` (lock at 3.32.0); `Ash.Info.Manifest` is the backbone. Note the new systemic coupling: filter operators, `required?`, aggregate nullability, sortable flags, and embedded-resource placement all come from ash's manifest generator — an ash bump alone can change generated TypeScript.
- **Custom decoration**: ash_typescript-owned data (type names and alias names, rpc_action and typed query config, routes, publications) is persisted under `custom.ash_typescript` on the manifest and read via `AshTypescript.Manifest.Custom` accessors — runtime never re-walks DSL state.
- **O(1) entrypoint lookups**: `AshTypescript.action_lookup/0`, `resource_lookup/0`, `type_lookup/0` back codegen, and `typed_query_lookup/0` maps typed-query names to entrypoints; the runtime reads its own `custom.ash_rpc` lookups.
- **Verifiers split**: RPC-extension verifiers moved to `lib/ash_typescript/manifest/verifiers/`; resource-scoped name/type verifiers remain in `lib/ash_typescript/resource/verifiers/`. They now run **when the manifest module compiles, not when the domain compiles** — error/warning site and timing changed, and the 7 old `AshTypescript.Rpc.Verifier*` modules no longer exist. RPC-config warnings likewise emit at manifest-module compile, and again on every codegen run (the Orchestrator re-runs the manifest verifiers).
- **Reachability** moved to `Ash.Info.Manifest.Generator.Reachability` (ash core).
**Behavioral notes**: generated TypeScript is **not** 1:1 with 0.17.3. The manifest now drives filter/sort operators, `required?`, aggregate nullability, and struct-calc classification, so the output changed in several places (filter operator sets, optional update `input?:`, `T | null` aggregates, `__type: "Relationship"` for struct-returning calcs, TypedMap `__primitiveFields` tightening, Zod/Valibot structural schemas). Field ordering also became alphabetical throughout. Confirm any codegen or runtime diff against these known changes before treating it as a regression.
**Key Files**: `lib/ash_typescript/manifest.ex` (Spark DSL module), `lib/ash_typescript/manifest/custom.ex` (accessors), `lib/ash_typescript/manifest/decorator.ex` + `transformers/` (decoration), `lib/ash_typescript/manifest/verifiers/`, `lib/ash_typescript/rpc/codegen/helpers/action_introspection.ex`
**Note**: The installer (`mix ash_typescript.install`) scaffolds the manifest module (`MyApp.AshTypescriptManifest` at `lib/my_app/ash_typescript_manifest.ex`) and sets the `manifest:` config automatically — see `create_manifest_module/2` and `add_ash_typescript_config/1` in `lib/mix/tasks/ash_typescript.install.ex`.

## 2026-02: Multi-File Orchestrator and DSL Enhancements

**Change**: Unified multi-file codegen orchestration, HTTP verb shortcuts for TypedController DSL, controller namespace support, and shared ImportResolver
**Why**: Simplify codegen coordination, improve DSL ergonomics, and enable route namespacing
**Impact**:
- **Orchestrator** (`codegen/orchestrator.ex`) now coordinates all file generation in a single pass, replacing the previous sequential approach in the mix task. It emits types, Zod, Valibot, RPC, routes, typed channels and namespace re-exports; the mix task adds the Markdown + JSON manifests
- **HTTP verb shortcuts**: `get :auth do`, `post :login do` etc. — cleaner syntax using Spark `auto_set_fields`. Positional method arg also supported: `route :auth, :post do`. Default method is `:get` when omitted.
- **Controller namespaces**: `namespace "auth"` at controller and route level, with route-level overriding controller-level. Generates `namespace/*.ts` re-export files.
- **ImportResolver** extracted as shared utility for import path resolution and namespace re-export generation (used by both RPC and controller codegen)
- **RouteConfigCollector** discovers typed controllers from config and resolves namespace precedence
- **CodegenTestHelper** wraps orchestrator for tests — `generate_all_content/0` and `generate_files/0`
- **RPC codegen** reduced to focused content generation; no longer responsible for monolithic output
**Key Commits**:
- `0077ef2` feat: add HTTP verb shortcuts and positional method arg to typed controller DSL
- `47a14bc` feat: add controller namespace support and simplify codegen orchestration
- `5d3c885` refactor: remove monolithic codegen and reduce public API
- `c97a05d` refactor: extract namespace reexport and import helpers into ImportResolver
- `097f4e7` test: add CodegenTestHelper and update all tests for orchestrator
**Key Files**: `lib/ash_typescript/codegen/orchestrator.ex`, `lib/ash_typescript/codegen/import_resolver.ex`, `lib/ash_typescript/typed_controller/dsl.ex`, `lib/ash_typescript/typed_controller/codegen/route_config_collector.ex`, `test/support/codegen_test_helper.ex`

## 2026-02: Typed Controller Feature Completion

**Change**: Added GET query parameter support, paths-only mode, and compile-time name validation for TypedController
**Why**: Complete the TypedController feature set to match RPC pipeline maturity
**Impact**:
- GET routes with arguments now generate query parameter path helpers using `URLSearchParams`
- `typed_controller_mode: :paths_only` config option generates only path helpers (no fetch functions)
- Route and argument names validated for TypeScript compatibility at compile time (reuses `AshTypescript.NameValidation.invalid_name?/1`)
- Path parameters validated at codegen time — every `:param` in router paths must have a matching DSL argument
**Key Commits**:
- `6669e22` feat: generate query params and typed path helpers
- `f4d790b` feat: add typed_controller_mode config for paths_only generation
- `cb56218` feat: validate route and argument names for TypeScript compatibility
- `d5ff7e9` feat: validate that path params have matching DSL arguments
**Key Files**: `lib/ash_typescript/typed_controller/codegen/route_renderer.ex`, `lib/ash_typescript/typed_controller/verifiers/verify_typed_controller.ex`

## 2026-01: TypedController — Standalone Spark DSL for Controller Routes

**Change**: Added `AshTypescript.TypedController` as a standalone Spark DSL that generates Phoenix controllers and TypeScript route helpers
**Why**: Need type-safe route helpers for controller-style actions (Inertia renders, redirects, OAuth flows) that don't fit the RPC pipeline pattern
**Impact**: Three-layer architecture (DSL → Generation → Rendering), compile-time controller module generation via `Module.create/3`, runtime request handling with type casting and validation
**Key Commit**: `546a15e` feat: add TypedController as standalone Spark DSL
**Key Files**: `lib/ash_typescript/typed_controller/`, `lib/ash_typescript/typed_controller/codegen/`
**Design Decision**: Completely independent from `Ash.Resource` — uses Spark DSL directly with colocated arguments and handler functions. Generated controllers delegate to `RequestHandler.handle/4` for consistent param processing.

## 2025-12-08: Field Processing and Formatting Architecture Simplification

**Change**: Unified type-driven dispatch pattern for field processing and value formatting
**Why**: Simplify the 11-module field processing system to a cleaner 3-module architecture; eliminate formatter_core.ex duplication
**Impact**:
- Field processing: 11 modules → 3 modules (`Atomizer`, `FieldSelector`, `FieldSelector.Validation`)
- Value formatting: Merged `formatter_core.ex` into unified `ValueFormatter` with direction parameter
- Both `FieldSelector` and `ValueFormatter` now use identical `{type, constraints}` dispatch pattern
**Key Changes**:
- Deleted: `formatter_core.ex`, `field_classifier.ex`, `field_processor.ex`, `validator.ex`, `utilities.ex`, 6 type processors
- Created: `value_formatter.ex` (unified formatting), `field_selector.ex` (unified field selection)
- `InputFormatter` and `OutputFormatter` now delegate to a unified `ValueFormatter` with `:input`/`:output` direction (today `AshRpc.ValueFormatter`, whose `format/5` takes `value, type, constraints, direction, runtime`; there is no `OutputFormatter` module any more)
**Benefits**: Single dispatch pattern across codebase, easier to reason about, fewer files to maintain

## 2025-11-07: Comprehensive Codebase Refactoring

**Change**: Major refactoring to eliminate code duplication and improve organization
**Why**: Reduce maintenance burden, improve discoverability, eliminate ~300 lines of duplicate code
**Impact**:
- `codegen.ex`: 1,539 → 64 lines (96% reduction, now a delegator)
- `requested_fields_processor.ex`: 1,289 → 68 lines (95% reduction, now a delegator)
- Type introspection: 89 scattered usages → 1 centralized module
- Formatters: 626 LOC with 70% duplication → 303 LOC + 430 shared core
- Verifiers: Moved to `resource/verifiers/` for consistent directory structure
- Filter types: Moved from top-level to `codegen/filter_types.ex` for logical grouping
**Key Modules Created**:
- `lib/ash_typescript/type_system/introspection.ex` - Centralized type introspection
- `lib/ash_typescript/codegen/` - focused modules (type_discovery, type_aliases, type_mapper, resource_schemas, helpers, schema_core, schema_formatter, filter_types); reachability in `Ash.Info.Manifest.Generator.Reachability` (ash core)
- `AshRpc.ValueFormatter` - Unified type-aware value formatting
- `AshRpc.FieldProcessing.*` - 3 specialized modules (atomizer, field_selector, field_selector/validation)
- `lib/ash_typescript/resource/verifiers/` - Organized verifier modules
**Benefits**: Single source of truth, better separation of concerns, improved maintainability, zero breaking changes

## 2025-09-16: Phoenix Channel RPC Actions

**Change**: Added Phoenix channel-based RPC action generation alongside HTTP-based functions
**Why**: Enable real-time applications to use the same type-safe RPC system over WebSocket connections
**Impact**: Optional feature that generates channel functions with identical pipeline integration and type safety
**Configuration**: `generate_phx_channel_rpc_actions: true` enables generation of functions with `Channel` suffix
**Key Files**: `lib/ash_typescript/rpc.ex` (config functions), `lib/ash_typescript/rpc/codegen.ex` (generation logic)
**Design Decision**: Additive approach - channel functions generated alongside, not instead of, HTTP functions for maximum flexibility

## 2025-08-19: Unified Schema Architecture

**Change**: Complete refactoring from multiple separate schemas to unified metadata-driven schema generation
**Why**: Previous system used separate schemas creating complex TypeScript inference and maintenance overhead
**Impact**: Single ResourceSchema per resource with `__type` metadata enables simpler, more predictable type inference
**Key Files**: `lib/ash_typescript/codegen.ex`, `lib/ash_typescript/rpc/codegen.ex`

## 2025-08-01: RPC Pipeline Complete Rewrite

**Change**: Complete rewrite from three-stage to four-stage architecture
**Why**: Performance issues, unclear separation of concerns, difficult debugging
**Impact**: 50%+ performance improvement, clean separation, fail-fast validation
**Pipeline Stages**: parse_request → execute_ash_action → process_result → format_output
**Key Files**: `AshRpc.Pipeline`, `AshRpc.RequestedFieldsProcessor`

## 2025-08-01: Tidewave MCP Integration

**Change**: Enabled Tidewave MCP server for runtime introspection
**Why**: Traditional shell debugging was inefficient for exploring runtime behavior
**Impact**: Real-time Elixir evaluation, faster debugging, interactive development
**Tools**: Use `mcp__tidewave__project_eval` for runtime evaluation

## 2025-07-17: RPC Headers Support

**Change**: Added optional headers parameter to all RPC config types
**Why**: Hardcoded CSRF token functionality wasn't suitable for all authentication setups
**Impact**: All RPC functions accept custom headers while maintaining backward compatibility

## 2025-07-16: Union Storage Mode Unification

**Change**: Unified `:map_with_tag` and `:type_and_value` union storage modes
**Why**: `:map_with_tag` unions were failing creation due to complex field constraints
**Impact**: Both union storage modes work identically
**Insight**: Simple union definitions without complex constraints required for `:map_with_tag`

## 2025-07-15: Type Inference System Overhaul

**Change**: Implemented schema key-based field classification system
**Why**: System incorrectly assumed all complex calculations return resources
**Impact**: System correctly detects calculation return types, only adds `fields` when needed
**Insight**: Schema keys eliminate field type ambiguity through direct key lookup

## 2025-07-15: Unified Field Format

**Change**: Removed backwards compatibility for `calculations` parameter
**Why**: Dual processing paths added complexity
**Impact**: Single processing path with unified field format
**Insight**: Single source of truth for field specifications is more maintainable

## 2025-07-15: Embedded Resources Support

**Change**: Complete TypeScript support for embedded resources with relationship-like architecture
**Why**: Embedded resources needed full type safety and field selection capabilities
**Impact**: Embedded resources work exactly like relationships with unified object notation
**Insight**: Dual-nature processing (attributes + calculations) requires three-stage pipeline