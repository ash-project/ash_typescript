<!--
SPDX-FileCopyrightText: 2025 Torkild G. Kjevik

SPDX-License-Identifier: MIT
-->

# TypeScript Testing and Validation

Comprehensive guide for testing organization and validation procedures for maintaining system stability.

## Test Structure

`test/ts/` holds these kinds of file. Don't rely on a hand-maintained tree or
counts: list them (`ls test/ts/shouldPass/*.ts`); the set grows regularly.

| Kind | Files |
|------|-------|
| **Type-level entry points** | `shouldPass.ts` (imports `shouldPass/`, `zod/shouldPass/`, `valibot/shouldPass/`), `shouldFail.ts` (the `shouldFail/` counterparts) |
| **Runtime entry points** | `runZodTests.ts`, `runValibotTests.ts`, `runChannelHookTests.ts`, `runRouteHelperTests.ts` (compiled *and executed*) |
| **Generated artifacts** | `generated.ts`, `ash_types.ts`, `ash_zod.ts`, `ash_valibot.ts`, `generated_routes.ts`, `generated_typed_channels.ts`, `MANIFEST.md`, `ash_rpc_manifest.json`, `account.ts`, `auth.ts`, `agreement/probes.ts` (`mix test.agreement`), `variants/` (`mix test.codegen_variants`) |
| **Hand-written support** | `customTypes.ts`, `customZodSchemas.ts`, `customValibotSchemas.ts`, `custom/` (nested schemas), `rpcHooks.ts`, `channelHooks.ts`, `routeHooks.ts`, `fixtures/stringTypeValues.json`, `variants/<name>/usage.ts` |
| **Not run by any script** | `structFieldSelection.ts`, `testStructFieldSelection.ts` |

`shouldPass/` covers CRUD, calculations, relationships, custom types, embedded
resources, unions, typed maps/structs, keyword/tuple, aggregates, pagination,
sorting, load restrictions, metadata, identities, channels, and lifecycle hooks.
`shouldFail/` mirrors these with `@ts-expect-error` negative cases.

## Testing Commands

```bash
# Generate and validate TypeScript
mix test.codegen
cd test/ts && npm run compileGenerated
npm run compileGeneratedRoutes # generated_routes.ts
npm run compileGeneratedTypedChannels # generated_typed_channels.ts
npm run compileGeneratedSchemas # ash_zod.ts / ash_valibot.ts, with exactOptionalPropertyTypes

# Test usage patterns (type-level only)
npm run compileShouldPass     # Valid patterns (must pass)
npm run compileShouldFail     # Invalid patterns (must fail)

# Execute generated validation schemas against fixture data
npm run testZod
npm run testValibot

# Execute the generated channel push helpers against a fake channel
npm run testChannelHooks

# Execute the generated RPC functions against failed responses
npm run testRpcRequests

# Execute the generated route helpers (query strings, fetch requests)
npm run testRouteHelpers

# Codegen variants (non-default settings), compiled against their usage.ts
cd ../.. && mix test.codegen_variants
cd test/ts && npm run compileVariants

# Field-selection types agree with the runtime (after mix test.codegen)
cd ../.. && mix test.agreement

# Run Elixir tests (do NOT prefix with MIX_ENV=test)
mix test
```

`testZod`/`testValibot` are the **only** path that exercises schema runtime
behavior. Always run them after touching custom-type schemas (`custom_types`
entries, built-ins), constraint generation, or any other validation codegen. Root-level equivalents:
`mix test.test_zod`, `mix test.test_valibot`.

`testChannelHooks` (`runChannelHookTests.ts`) runs the generated
`executeActionChannelPush` / `executeValidationChannelPush` helpers against a
fake channel, with the `beforeChannelPush` hooks of `channelHooks.ts`: run it
after touching the channel push helpers in `rpc/codegen/typescript_static.ex`.
Root-level equivalent: `mix test.test_channel_hooks`. Its cases also call
generated `validate…Channel` functions (result and error replies, `getBy` in
the payload).

`testRpcRequests` (`runRpcRequestTests.ts`) runs generated RPC and validation
functions through a `customFetch` that answers with non-2xx responses: an RPC
failure body is the function's result and the `afterRequest` hook's (`rpcHooks.ts`
records them in `hookResults`), any other body is a `network_error` and a `null`
hook result. Run it after touching the request helpers in
`rpc/codegen/typescript_static.ex`. Root-level equivalent:
`mix test.test_rpc_requests`.

`testRouteHelpers` (`runRouteHelperTests.ts`) runs the generated GET helper of
the `search` route: the query string (array arguments as repeated `tags[]`
pairs) and the request its fetch function makes through `customFetch`.
Root-level equivalent: `mix test.test_route_helpers`.

The compile-only scripts pass `--noEmit`; each runtime script (`testZod`,
`testValibot`, `testChannelHooks`, `testRpcRequests`, `testRouteHelpers`) emits into its own
`test/ts/build/<name>/` (gitignored). Keep it that way: `mix check` runs them in
parallel, and a shared `.js` output let one script load another's ES-module
build.

`mix check`'s `compile_test` tool compiles the test env once (`MIX_ENV=test`,
warnings as errors) before `ex_unit`, `test_codegen`, `test_codegen_variants`
and `selection_agreement` start: compiling a stale `_build/test` from several
tools at once raced (missing beams, "module not available").

### Coverage

`mix check` runs the suite as `mix test --cover`, which fails below the 90%
`test_coverage` threshold in `mix.exs`. The total measures the library: the
installer, the modules Spark generates for each DSL section and entity, and
the `test/support` fixtures (`AshTypescript.Test.*`, their derived `Inspect`
impls, `AshTypescript.TestApp` and the `AshMoney` / `AshDoubleEntry` stubs)
are in `ignore_modules`. `cover/` holds one HTML page per module
(`cover/Elixir.<Module>.html`); a missed line is a `<tr class="miss">` row.
New code comes with a test that reaches it, or is removed when nothing can
reach it.

### Codegen variants

`mix test.codegen_variants` (`AshTypescript.Test.CodegenVariants`,
`test/support/codegen_variants.ex`) generates the codegen output under
non-default settings into gitignored `test/ts/variants/<name>/`, one `mix run`
process setting each variant's config with `Application.put_env`:
`no_rpc_types` (no `output_file`), `paths_only` (`typed_controller_mode`),
`path_params_args` (`typed_controller_path_params_style: :args`, with
`Session`'s `item_page` route whose path param `new` is bound as `newParam`),
`base_path_string` and `base_path_runtime` (`typed_controller_base_path`), and
`pascal_rpc` (the manifest redecorated `:pascal_case`, with its own committed
`rpcHooks.ts` / `channelHooks.ts`). Each variant has a committed `usage.ts`:
calls that must type-check and `@ts-expect-error` calls that must not.
`npm run compileVariants` compiles them all, each with its `ash_zod.ts` and
`ash_valibot.ts` (`test/ts/variants/tsconfig.json`, the `compileGenerated`
flags). To add a variant, add it to `variants/0`, write
its `usage.ts`, and run both commands.

### Selection agreement

`mix test.agreement` (`AshTypescript.Test.SelectionAgreement`,
`test/support/selection_agreement.ex`) checks that each generated
`<Action>Fields` type accepts exactly the field selections ash_rpc accepts,
with the selections generated from the manifest instead of written by hand.
It walks the selection space of every rpc_action with a `Fields` type
(rpc_actions with the same root, action type and load restrictions share one
sample) through embedded resources, typed maps and structs, union members,
relationships (one hop) and calculation and aggregate values, and emits
single-path probes: an empty top-level list, each child bare, each complex
child nested one child at a time, an empty nested list, an unknown name and a
nested list on a scalar.
Calculations with a required argument are left out.

Each probe gets two verdicts. The runtime's comes from
`AshRpc.Pipeline.parse_request/3`; an error that isn't a field-selection
error raises. The types' comes from `npm run compileAgreement` over the
gitignored `test/ts/agreement/probes.ts`, where each probe is one line,
`<selection> satisfies <Action>Fields`, so each `tsc` error names its probe.

Disagreements are judged against rules, one per category of probe:
`known_bugs/0` (each names where its fix belongs, `:types` or `:ash_rpc`),
`intended_differences/0` (the types deliberately stricter than the runtime)
and `stated_exceptions/0` (the types deliberately looser: `fields: []`, which
the runtime rejects as `empty_fields_array`, stays allowed because a `Fields`
type is an array). The check fails on a disagreement no rule explains, a rule that
explains none (its fix landed: remove the rule), an intended difference where
the types accept what the runtime rejects, and a probe two rules explain. The
summary prints each rule's count. `known_bugs/0` only shrinks: fixing a
category removes its rule, and the check failing without that rule is the
red test for the fix. `selection_agreement_test.exs` tests the harness (how
`tsc` output and rules are read) and that the probes still reach every kind
of position.

## Test Categories

Representative files (not exhaustive — `ls` the directories for the full set):

### Valid Usage Tests (shouldPass/)
- **operations.ts**: Basic CRUD with field selection
- **calculations.ts**: Self calculations with arguments and nesting
- **relationships.ts**: Calculation field selection with relationships
- **customTypes.ts**: Custom type field selection and input validation
- **embeddedResources.ts**: Embedded resource field selection and calculations
- **unionTypes.ts**: Union field selection and array unions
- **typedMaps.ts** / **typedStructs.ts**: Typed-container nested selection
- **complexScenarios.ts**: Multi-feature combination tests

### Invalid Usage Tests (shouldFail/)
- **invalidFields.ts**: Non-existent fields and invalid relationships
- **invalidCalcArgs.ts**: Wrong argument types and missing required args
- **invalidStructure.ts**: Invalid nesting and missing properties
- **typeMismatches.ts**: Wrong type assignments and invalid field access
- **unionValidation.ts**: Invalid union field syntax
- **loadRestrictions.ts**: Fields excluded by `allowed_loads`/`denied_loads`

## Critical Safety Principles

1. **Never Skip TypeScript Validation** - Always run TypeScript compilation after changes
2. **Test Multi-Layered System** - Validate Elixir backend, TypeScript frontend, and type inference
3. **Classify Every Behavior Change** - An unexplained generated-output delta is
   a regression until shown to be intentional

## Pre-Change Baseline Checks

Run these before making changes to establish working baseline:

```bash
mix test                              # All Elixir tests passing
mix test.codegen                      # TypeScript generation successful
cd test/ts && npm run compileGenerated # Generated TypeScript compiles
cd test/ts && npm run compileGeneratedRoutes # Generated route helpers compile
cd test/ts && npm run compileGeneratedTypedChannels # Generated typed channels compile
cd test/ts && npm run compileGeneratedSchemas # Zod/Valibot schema files compile
cd test/ts && npm run compileShouldPass # Valid patterns work
cd test/ts && npm run compileShouldFail # Invalid patterns rejected
cd test/ts && npm run testZod          # Zod schemas execute against fixtures
cd test/ts && npm run testValibot      # Valibot schemas execute against fixtures
cd test/ts && npm run testChannelHooks # Channel push helpers run with channelHooks.ts
cd test/ts && npm run testRpcRequests  # RPC functions handle failed responses
cd test/ts && npm run testRouteHelpers # Route helpers build URLs and requests
mix test.codegen_variants && (cd test/ts && npm run compileVariants) # Non-default settings compile
mix test.agreement                     # Field-selection types agree with the runtime
```

**If any baseline check fails, STOP and fix before proceeding.**

## Change-Specific Validations

### Typed Controller Changes
When modifying `lib/ash_typescript/typed_controller/` modules:

```bash
# Codegen output validation
mix test test/ash_typescript/typed_controller/codegen_test.exs

# Request handler (argument extraction, casting, validation, dispatch)
mix test test/ash_typescript/typed_controller/request_handler_test.exs

# Router matching and multi-mount
mix test test/ash_typescript/typed_controller/router_introspection_test.exs

# Compile-time verification (unique names, valid types, TS name validation)
mix test test/ash_typescript/typed_controller/verify_typed_controller_test.exs

# Namespace grouping and re-exports
mix test test/ash_typescript/typed_controller/namespace_test.exs

# Base path prefixing
mix test test/ash_typescript/typed_controller/base_path_test.exs

# Full typed controller test suite
mix test test/ash_typescript/typed_controller/

# Validate generated routes compile
mix test.codegen
cd test/ts && npm run compileGenerated
```

**Key test fixtures:**
- `test/support/resources/session.ex` — test typed controller module
- `test/support/routes_test_router.ex` — single-mount and multi-mount test routers

**Argument semantics (0.18 / B11):** route arguments follow Ash action-argument
semantics end to end. Constraints are validated and folded at compile time by
`typed_controller/transformers/fold_argument_constraints.ex` (invalid constraints
are now compile errors), the handler runs `cast_input` → `apply_constraints` →
`allow_nil?` recheck, and route Zod fields compose through the same
`SchemaCore.compose_input_field/5` as RPC action inputs. When changing any of
these, also run `npm run testZod` / `npm run testValibot`.

### Type System Changes
When modifying `lib/ash_typescript/codegen/` modules (type_mapper.ex, resource_schemas.ex, etc.) or `lib/ash_typescript/rpc/codegen.ex`:

```bash
# Full type generation testing
mix test test/ash_typescript/typescript_codegen_test.exs
mix test test/ash_typescript/codegen/
mix test test/ash_typescript/manifest/
mix test test/ash_typescript/rpc/codegen_determinism_test.exs
```

**Unmapped types are a compile-time error now** — don't grep generated output
for `any`. The `VerifyMappableTypes` manifest verifier
(`lib/ash_typescript/manifest/verifiers/verify_mappable_types.ex`) aggregates
every unmappable reachable type into one `DslError`, and `TypeMapper` raises
`unsupported type ... AshTypescript cannot map it to a TypeScript type.` as a
backstop. Remaining `any`s are deliberate (`:term`, File/Function, module-less
unknowns). To audit them: `grep -c ': any' test/ts/ash_types.ts`.

**Client names.** Codegen takes every client name from `AshTypescript.Codegen.ClientNames`
(see [field-argument-name-mapping.md](features/field-argument-name-mapping.md#where-codegen-gets-names)).
When a change touches naming, also run:

| Test | Pins |
|---|---|
| `test/ash_typescript/codegen_name_source_guard_test.exs` | No codegen module but `ClientNames` reads `field_names`, `argument_names` or `typescript_field_names/0` |
| `test/ash_typescript/codegen/client_names_test.exs` | `ClientNames` readers, and the `ArgumentError` on a miss |
| `test/ash_typescript/codegen/client_names_agreement_test.exs` | Emitted resource and type keys equal the decorated names under camel, snake and pascal case |
| `test/ash_typescript/codegen/manifest_names_mismatch_test.exs` | Each place codegen once disagreed with the runtime (typed-map returns, `getBy`, metadata, typed queries, `:struct` without `instance_of`, relationship filter keys), generated and run |
| `test/ash_typescript/codegen/unexposed_relationships_test.exs` | No relationship, filter/sort type or output schema for unexposed resources |
| `test/ts/shouldFail/getByMappedField.ts`, `test/ts/shouldFail/unexposedRelationships.ts` | The unmapped `getBy` key and unexposed relationships don't type-check |

Their fixtures: `get_subscription_by_user_and_active` (`get_by: [:user_id, :is_active?]`),
`Task.owner_1` (`field_names owner_1: "owner"`), `AshTypescript.Test.InputParsing.StructNoInstance`,
`NotExposed` as the struct argument of `Todo.assign_to_not_exposed`, and
`test/support/resources/schema_fixtures/domain.ex` (makes the schema-fixture embedded
resources reachable, so their manifest decorates them).

Generated `test/ts` output (`generated.ts`, `ash_types.ts`, the manifests, …) is
gitignored, so `git diff` shows nothing: review a codegen change with the snapshot
diff under [Breaking Change Detection](#breaking-change-detection).

Note `mix test.codegen --dry-run` only prints files whose content **differs**
from disk — it is silent when generated output is already current, so it is not
a usable inspection tool on a clean tree.

### Runtime Changes
Runtime behaviour is tested in ash_rpc.
After an ash_rpc bump, run `mix test test/ash_typescript/rpc/` here; the integration subset is
listed in [rpc-integration.md](features/rpc-integration.md).

## Breaking Change Detection

Codegen emits ~10 artifacts, so a `generated.ts`-only diff misses most changes
(`ash_types.ts`, `ash_zod.ts`, `ash_valibot.ts`, `ash_rpc_manifest.json`, …).
Snapshot the whole tree to a scratch dir **outside the repo** — a stray `.ts`
inside `test/ts/` fails the reuse lint.

```bash
# Before changes
mix test.codegen
cp -r test/ts /tmp/ts_before

# After changes
mix test.codegen
diff -ru /tmp/ts_before test/ts --exclude=node_modules --exclude='*.js'
```

Look for: removed properties, changed types, new required properties.
Expect benign noise — field order is alphabetical and manifest-derived — and
classify every remaining hunk before calling it a regression.

## Adding New Tests

1. **For valid patterns**: Add to appropriate shouldPass/ file
2. **For invalid patterns**: Add to appropriate shouldFail/ file with `@ts-expect-error`
3. **New categories**: Create new files and update entry points
4. **Include comments**: Explain what should pass/fail and why

**Use regex for structure validation, not String.contains?**

No ExUnit tag exclusions are configured (`test/test_helper.exs` has no
`ExUnit.configure(exclude: ...)`) — tests that trigger compile-time warnings run
in CI and assert on warning bodies.

### Tests That Define Their Own Domain

Codegen and the runtime pipeline read everything from a manifest module, so a
test that defines an inline domain needs a scoped manifest rather than the
app-wide `AshTypescript.Test.Manifest`:

```elixir
defmodule MyTest.InlineManifest do
  use AshTypescript.Manifest, domains: [MyTest.InlineDomain]
end
```

Pass it explicitly where an API accepts one: `manifest: AshTypescript.manifest(MyTest.InlineManifest)`
to `AshRpc.run_action/4`, or `AshTypescript.Manifest.verify_for_domains/1`.
See `test/ash_typescript/manifest/` for worked examples.

### Tests That Need Other Typed Controllers or Channels

The manifest module's `typed_controllers:` / `typed_channels:` options are the only
source of typed modules (`AshTypescript.Test.Manifest` lists the fixture ones), so a
test never sets them with `Application.put_env/3`. Build a scoped manifest with
`AshTypescript.Test.InlineManifest.build!/1` (`test/support/inline_manifest.ex`), which
compiles one manifest module per distinct option set, and scope it:

```elixir
manifest = AshTypescript.Test.InlineManifest.build!(typed_controllers: [MyTest.Session], typed_channels: [])

AshTypescript.with_manifest(manifest, fn -> ... end)
```

`body:` adds quoted DSL to the module, such as a `custom_types` section. It defaults
to the test manifest's entries (`AshTypescript.Test.InlineManifest.app_custom_types/0`),
which a manifest over the whole test app needs: decoration rejects `GeoPoint`
without its `map` entry, and codegen can't map the `scalar` ones without theirs.
Pass `body: nil` for a module without a `custom_types` section.

Codegen reruns the manifest verifiers on the configured `:manifest` module, not on the
`with_manifest/2` override: to get a verifier error from codegen, also set `:manifest`
to the inline module (`AshTypescript.Test.InlineManifest.module_for/1`) and restore it
on exit. Test-local custom types `use AshTypescript.Test.PassThroughType` (a
pass-through `use Ash.Type`; options `storage:`, default `:map`, and `constraints:`).

## Asserting on Generated TypeScript in Elixir Tests

**CRITICAL: Never read from `test/ts/generated.ts` in tests.** This file may be stale or out of sync with the current codebase. Instead, generate the TypeScript programmatically and assert on the resulting string.

### Correct Pattern — CodegenTestHelper

Use `AshTypescript.Test.CodegenTestHelper` which wraps the multi-file `Orchestrator`:

```elixir
defmodule AshTypescript.Rpc.MyFeatureTest do
  use ExUnit.Case, async: true

  setup_all do
    # Generate all files and concatenate — ensures fresh output through Orchestrator
    {:ok, generated_content} =
      AshTypescript.Test.CodegenTestHelper.generate_all_content()

    {:ok, generated: generated_content}
  end

  describe "TypeScript codegen" do
    test "generates correct type for my feature", %{generated: generated} do
      assert generated =~ ~r/function myAction.*input: MyInput/s
    end
  end
end
```

### When to Use `generate_files/0` Instead

Use `generate_files/0` when you need to inspect specific files (e.g., check that a type lands in the correct output file):

```elixir
setup_all do
  {:ok, files} = AshTypescript.Test.CodegenTestHelper.generate_files()
  {:ok, files: files}
end

test "routes go to routes file", %{files: files} do
  routes = AshTypescript.Test.CodegenTestHelper.routes_content(files)
  assert routes =~ "authPath"
end
```

Helper extractors: `rpc_content/1`, `types_content/1`, `zod_content/1`, `routes_content/1`.

For typed controller tests that need custom router options, use `generate_controller_content/1`:

```elixir
{:ok, content} =
  AshTypescript.Test.CodegenTestHelper.generate_controller_content(
    router: MyCustomRouter
  )
```

### Why This Matters

1. **Test Isolation**: Tests don't depend on external file state
2. **Reproducibility**: Tests always use freshly generated output via the Orchestrator
3. **CI Reliability**: No need to ensure generated files are up-to-date before running tests
4. **Multi-file Aware**: Tests work with the orchestrated multi-file output, not a single monolithic file
5. **Accurate Results**: Assertions reflect current codegen behavior, not cached output

### Anti-Pattern (Do NOT Do This)

```elixir
# BAD - Reading from file that may be stale
test "my feature generates correctly" do
  generated = File.read!("test/ts/generated.ts")  # WRONG!
  assert generated =~ "myFunction"
end
```

### Reference Examples

See these test files for the correct pattern:
- `test/ash_typescript/rpc/rpc_function_generation_mapped_fields_test.exs`
- `test/ash_typescript/rpc/rpc_identities_test.exs`
- `test/ash_typescript/rpc/rpc_composite_primary_key_test.exs`
- `test/ash_typescript/typed_controller/namespace_test.exs` (file-level assertions)

## Testing Unconstrained Maps

When testing actions with unconstrained map inputs or outputs, follow these specific patterns.
The TypeScript below is illustrative shape-only pseudo-code — for real, compiling
cases see `test/ts/shouldPass/untypedMaps.ts`.

### Valid Patterns (shouldPass/)
```typescript
// Test unconstrained map input - any structure allowed
const result = await processRawData({
  input: {
    rawData: {
      user_name: "john",        // snake_case preserved
      created_at: "2024-01-01", // No camelCase conversion
      nested_data: { arbitrary: "structure" },
      arrays: [1, 2, 3],
      booleans: true
    } as Record<string, any>
  }
  // Note: no fields parameter for unconstrained outputs
});

// Verify result structure - result.data is Record<string, any>
if (result.success) {
  // Field names should be preserved as-is from Elixir
  const userData = result.data.user_name;  // snake_case access
  const createdAt = result.data.created_at;
}
```

### Testing Guidelines for Unconstrained Maps

1. **Input Validation**: Test with various arbitrary map structures
   - Nested objects with mixed field name conventions
   - Arrays, primitives, and complex structures
   - Snake_case and camelCase field names

2. **Output Validation**: Verify entire map is returned
   - No field selection processing applied
   - Original field names preserved from Elixir
   - Complete data structure returned

3. **Type Safety**: Ensure TypeScript compilation
   - `Record<string, any>` types used for unconstrained maps
   - No type errors for arbitrary structures
   - Proper function signature (no fields parameter for outputs)

4. **Field Name Preservation**: Critical test case
   - Input: snake_case field names passed through unchanged
   - Output: Elixir field names returned without camelCase conversion

### Elixir Test Patterns

Two things to get right in RPC-level tests:

- **There is no `"resource"` param.** The `AshRpc.Entrypoint` is resolved
  from `params["action"]` alone — RPC action names are
  globally unique entrypoints in `manifest.custom.ash_rpc.entrypoints`. There is no
  separate typed-query wire param (a request without `action` gets
  `missing_required_parameter` for `action`); typed queries run server-side via
  `AshTypescript.run_typed_query/4`, which passes the entrypoint with the
  `entrypoint:` option.
- **The source must be a `%Plug.Conn{}`, `%Phoenix.Socket{}` or
  `%AshRpc.Context{}`.** `AshRpc.Context.from_source/1` has no clause for a bare
  `%{}`.

```elixir
test "runs an action through the full pipeline" do
  conn = %Plug.Conn{} |> Plug.Conn.put_private(:ash, %{actor: nil, tenant: nil})

  params = %{
    "action" => "list_todos",
    "fields" => ["id", "title"]
  }

  result = AshRpc.run_action(AshTypescript.RpcProfile, conn, params)

  assert result["success"] == true
  assert is_list(result["data"])
end
```

### Varying formatters and `not_found_error?` in tests

Formatters and the global `not_found_error?` are baked into the manifest at
compile time — `Application.put_env/3` in a test has **no effect**. Instead,
build a re-decorated manifest and pass it explicitly (both are `async: true`
safe):

Always use `AshTypescript.Manifest.redecorate/2`, never `AshRpc.Manifest.redecorate/2`:
the ash_rpc function rebuilds `custom.ash_rpc` only, so typed controller routes and
channel publications would keep the old formatter's names.
`test/ash_typescript/redecorate_guard_test.exs` fails on any other caller.

```elixir
manifest = AshTypescript.Manifest.redecorate(AshTypescript.manifest(), output_formatter: :pascal_case)

# Runtime (run_action / validate_action / run_typed_query)
AshRpc.run_action(AshTypescript.RpcProfile, conn, params, manifest: manifest)

# Codegen, typed controllers, typed channels: process-scoped override
AshTypescript.with_manifest(manifest, fn -> ... end)
CodegenTestHelper.generate_all_content(:ash_typescript, manifest: manifest)
```

For unconstrained/untyped map coverage, follow the existing suites rather than
inventing fixtures:
- `test/ts/shouldPass/untypedMaps.ts` (the generated types)
- ash_rpc's `unconstrained_map_test.exs` (the runtime)

## Final Validation Checklist

- [ ] `mix test` - All Elixir tests pass
- [ ] `mix test.codegen` - TypeScript generates without errors
- [ ] `cd test/ts && npm run compileGenerated` - Generated TypeScript compiles
- [ ] `cd test/ts && npm run compileGeneratedRoutes` - Generated route helpers compile
- [ ] `cd test/ts && npm run compileGeneratedTypedChannels` - Generated typed channels compile
- [ ] `cd test/ts && npm run compileGeneratedSchemas` - Generated Zod/Valibot schema files compile under `exactOptionalPropertyTypes`
- [ ] `cd test/ts && npm run compileShouldPass` - Valid patterns work
- [ ] `cd test/ts && npm run compileShouldFail` - Invalid patterns fail correctly
- [ ] `cd test/ts && npm run testZod` - Zod schemas execute against fixtures
- [ ] `cd test/ts && npm run testValibot` - Valibot schemas execute against fixtures
- [ ] `cd test/ts && npm run testChannelHooks` - Channel push helpers run with `channelHooks.ts`
- [ ] `cd test/ts && npm run testRpcRequests` - RPC functions handle failed responses
- [ ] `cd test/ts && npm run testRouteHelpers` - Route helpers build URLs and requests
- [ ] `mix test.codegen_variants` then `cd test/ts && npm run compileVariants` - Codegen variants compile
- [ ] `mix test.agreement` - Field-selection types agree with the runtime (no unexplained disagreements or stale rules)
- [ ] `mix format --check-formatted` - Code formatting maintained
- [ ] `mix credo --strict` - No linting issues
- [ ] Every generated-output delta classified as intentional