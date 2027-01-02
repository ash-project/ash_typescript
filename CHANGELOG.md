<!--
SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs.contributors>

SPDX-License-Identifier: MIT
-->

# Change Log

All notable changes to this project will be documented in this file.
See [Conventional Commits](Https://conventionalcommits.org) for commit guidelines.

<!-- changelog -->

## [v0.21.0](https://github.com/ash-project/ash_typescript/compare/v0.20.1...v0.21.0) (2027-01-02)

RPC errors carry no text for developers by default, and over HTTP an action
that raises is answered with an error status, usually 500. Regenerate the
client when you upgrade, and see the
[upgrade guide](documentation/upgrading/upgrading-to-0.21.md) for every change.
Requires Ash 3.43.3 or later, which fixes several security advisories.

### Breaking Changes:

* typed-controller: reraise 500s after responding and hide cast exception messages by [@Torkan](https://github.com/Torkan)

* codegen: return the errors of a non-2xx RPC failure to callers and hooks by [@Torkan](https://github.com/Torkan)

* rpc: set how much detail errors carry in the RPC profile an endpoint runs with, on ash_rpc 0.5. `config :ash_typescript, policies:` and the domain option `show_raised_errors?` are removed by [@Torkan](https://github.com/Torkan)



### Features:

* installer: generate an RPC profile with a development switch by [@Torkan](https://github.com/Torkan)

## [v0.20.1](https://github.com/ash-project/ash_typescript/compare/v0.20.0...v0.20.1) (2026-12-15)

### Features:

* codegen: field selections accept readonly arrays, so a selection kept in an `as const` constant can be passed as `fields`, spread, or nested inside another selection without `satisfies` (`const PRICE_FIELDS = ["id", { price: ["currency", "amount"] }] as const`). Every selection list takes them: relationships and their query envelopes, embedded resources, typed maps and declared custom types (Money's sub-fields included), union members, and calculation and generic action fields. Results infer as for the equivalent mutable selection, and only TypeScript types change. The same holds in 0.19.4, so a readonly selection that compiles there still compiles after the upgrade. The exported `…Fields` aliases stay mutable; action functions, `Infer…Result` types and `…Config` types take `Readonly<…Fields>`, and `ActionConfig.fields` (seen by request hooks) is a `ReadonlyArray`. An empty selection (`fields: []`) now infers records without fields (`{}`) instead of `unknown`; the server still rejects an empty top-level list with `empty_fields_array`. by [@Torkan](https://github.com/Torkan)

## [v0.20.0](https://github.com/ash-project/ash_typescript/compare/v0.19.3...v0.20.0) (2026-12-10)

### Breaking Changes:

* deps: requires Elixir 1.18+ (was 1.15; ash_rpc needs `~> 1.18`) and a newer Ash (see `mix.exs`)

* resource: an `argument_names` entry must name a declared argument of its action. An entry for an attribute the action accepts, an unknown input or an unknown action is reported as `Invalid argument_names configuration found`, a warning when the resource compiles (an error under `--warnings-as-errors`), and fails codegen; before, it was ignored. An entry now also wins over the client name of a field the argument shares a name with, and the generated-name check reports it when it is not a TypeScript identifier. Map accepted attributes with `field_names` (see the [upgrade guide](documentation/upgrading/upgrading-to-0.20.md#argument_names-entries-must-name-arguments))

* rpc: the server-side RPC runtime moved to the `AshRpc` namespace in the new `ash_rpc` dependency, with `AshTypescript.RpcProfile` as ash_typescript's profile. See the [upgrade guide](documentation/upgrading/upgrading-to-0.20.md) for before/after examples:

  * `AshTypescript.Rpc.run_action/3` / `validate_action/3` → `AshRpc.run_action(AshTypescript.RpcProfile, conn, params)` / `AshRpc.validate_action/4`, or `AshRpc.Plug.run/2` / `AshRpc.Plug.validate/2` in controllers (the installer now generates these)

  * `AshTypescript.Rpc.run_typed_query(:my_app, name, params, conn)` → `AshTypescript.run_typed_query(name, params, conn)` (`params` is now required)

  * `AshTypescript.Rpc.Error` → `AshRpc.Error`, `AshTypescript.Rpc.ErrorHandler` → `AshRpc.ErrorHandler`, `AshTypescript.Rpc.DefaultErrorHandler` → `AshRpc.DefaultErrorHandler`; `AshTypescript.Rpc.ValidationErrorSchemas` removed

  * hand-written channel `handle_in("run" | "validate", …)` → `use AshRpc.Channel, profile: AshTypescript.RpcProfile` (or `AshRpc.Channel.run/3` / `validate/3`)

  * `output_field_formatter` and global `not_found_error?` are read when the manifest compiles; runtime changes have no effect

  * validation is native (no AshPhoenix; the `ash_phoenix` dependency is replaced by `phoenix`): missing required inputs report `required` instead of `invalid_attribute` with the message template `attribute %{field} is required` / `argument %{field} is required` (the client name in `vars.field`) instead of `is required`, bad argument casts report `invalid_argument`, and atomic validations on update/destroy only run during `run_action`

  * the `typed_query_action` wire param is removed

  * a `tenant` request param now overrides the transport tenant on channels as well as HTTP

  * a domain's `error_handler` / `show_raised_errors?` now apply to the errors of building and running the action (Ash's own errors and exceptions) in both `validate_action` and `run_action`, including execution errors in `run_action` that previously skipped them. A handler may now receive error types it never saw before. Request errors the runtime reports while parsing the request (`action_not_found`, `unknown_input`, field-selection errors, …) and exceptions that escape the action still don't pass through them

  * exceptions raised while handling a request no longer propagate to the caller. They are logged with their stacktrace and returned as a generic failure response (`unknown_error` for a plain exception)

  * removed public functions:

    * `AshTypescript.rpc_action_lookup/1`

    * `AshTypescript.FieldFormatter.format_fields/2` and `format_output_field_names/2` (same signatures in `AshRpc.FieldFormatter`), and `parse_input_field/2`, `parse_input_fields/2`, `parse_input_value/2`, `format_sort_string/2`, `resolve_field_name/2` and `compute_field_name/2` (no replacement: request keys are matched exactly; `format_field_name/2` remains, internal now)

    * `AshTypescript.Manifest.Custom.authorize_bulk_strategy/1` (now `AshRpc.Manifest.Custom.authorize_bulk_strategy/1`), `reverse_field_name_mappings/1` (look names up with `AshRpc.Manifest.Custom.original_field_name/2`), `argument_name_mappings_for_action/2` (now `AshRpc.Manifest.Custom.argument_name_overrides/2`) and `action_input_expected_keys/2` (now `AshRpc.Manifest.Custom.action_expected_input_keys/1`, without the formatter)

    * `AshTypescript.Helpers.snake_to_camel_case/1`, `pascal_to_snake_case/1` and `ash_resource?/1`

    * `AshTypescript.TypeSystem.Introspection.is_resource_instance_of?/1`

    * `AshTypescript.FieldFormatter.format_field_for_client/3`, `AshTypescript.Helpers.format_mapped_output_field/2` and `typescript_field_names_reverse/1`, `AshTypescript.Resource.Info.get_formatted_field/3` and the `AshTypescript.Resource.Transformers.PersistFormattedFields` transformer, and `AshTypescript.Manifest.Custom.formatted_field_name/3` (codegen reads client names from the `custom.ash_rpc` decoration)

    * `AshTypescript.Manifest.Custom.typescript_resource?/1` (use `AshRpc.Manifest.Custom.exposed?/1`)

    * `AshTypescript.Manifest.Custom.metadata_field_mappings/1`, `reverse_metadata_field_mappings/1`, `exposed_metadata_fields/1`, `load_restrictions/1`, `filtering_enabled?/1` and `sorting_enabled?/1`, and those keys of an entrypoint's `custom.ash_typescript` (read the options off the wire `AshRpc.Entrypoint`, from `AshRpc.Manifest.entrypoint_lookup/1`)

    * `AshTypescript.Codegen.Helpers.is_complex_return_type/2`, `AshTypescript.Codegen.ZodSchemaGenerator.get_zod_type/2` and `AshTypescript.Rpc.Codegen.TypeGenerators.RestrictedSchema.has_load_restrictions?/1`

    * `AshTypescript.TypeSystem.Introspection.build_reverse_field_names_map/1`, `is_embedded_resource?/1`, `is_primitive_type?/1`, `get_inner_type/1`, `is_ash_type?/1`, `has_field_constraints?/1`, `get_field_spec_type/2`, `has_typescript_field_names?/1` and `unwrap_new_type/2`

    * `AshTypescript.Codegen.FilterTypes.generate_filter_type/2`, `generate_filter_types/1,2` and `generate_filter_field_arrays/1` (the forms that take a `resource_lookup` remain, internal now)

    * `AshTypescript.Rpc.Info.get_original_metadata_field_name/2`

    * `AshTypescript.Installer.Esbuild.get_inertia_ssr_entry_file/1` (an internal module)

    * `AshTypescript.TypedChannel.Codegen.generate_channel_types/1,2` and `generate_channel_functions/1,2` (`generate_all_channel_types/1` / `generate_all_channel_functions/1` remain, internal now)

    * `AshTypescript.Rpc.Info.get_mapped_metadata_field_name/2`, `AshTypescript.Resource.Info.get_mapped_field_name/2` and `get_mapped_argument_name/3`, and `AshTypescript.TypeSystem.Introspection.get_typescript_field_names_map/1` (the explicit overrides are `AshTypescript.Resource.Info.typescript_field_names!/1` / `typescript_argument_names!/1`, the rpc_action's `metadata_field_names` and a type's `typescript_field_names/0`)

    * `AshTypescript.Manifest.Custom.ash_typescript/1`, `field_name_mappings/1`, `mapped_field_name/2`, `original_field_name/2`, `mapped_argument_name/3`, `original_argument_name/3`, `type_field_name_mappings/1`, `reverse_type_field_name_mappings/1`, `type_field_name_mappings_pair/1`, `relationship_read_action/1`, `action_input_field_types/1` and `resource_config/1`, and the `resource_config` key of an entrypoint's `custom.ash_typescript` (the `custom.ash_rpc` readers they delegated to are in `AshRpc.Manifest.Custom`: `field_name_overrides/1`, `field_name_override/2`, `original_field_name/2`, `argument_name_override/3`, `original_argument_name/3`, `type_field_name_overrides/1`, `type_field_name_overrides_pair/1`, `relationship_read_action/1`, `action_input_field_types/1`)

    * `AshTypescript.Codegen.generate_all_schemas_for_resource/2,3` and `generate_input_schema/1` and their `ResourceSchemas` twins, `SchemaCore.generate_schema_for_resource/2,3`, `ZodSchemaGenerator.generate_zod_schemas_for_resources/1` and `generate_zod_schema_for_resource/1`, and `ValibotSchemaGenerator.generate_valibot_schema_for_resource/1` (run `mix ash_typescript.codegen`, or `AshTypescript.Codegen.Orchestrator`)

    * `AshTypescript.Rpc.Codegen.Helpers.ActionIntrospection.get_action!/2` (use `Ash.Info.Manifest.get_action/3` over `Ash.Info.Manifest.action_lookup/1`, which returns `nil` on a miss), `format_input_name/4,5` and `accepted_attribute?/3` (ash_rpc checks input name collisions); `AshTypescript.Helpers.camel_to_snake_case/1` and `formatted_args_field/0`; `AshTypescript.Rpc.output_field_formatter/0` (use the `output_field_formatter` config key, fixed when the manifest compiles)

    * `AshTypescript.Rpc.Codegen.RpcConfigCollector.entrypoint_for/2` (read the wire `AshRpc.Entrypoint` from `AshRpc.Manifest.entrypoint_lookup/1`) and `AshTypescript.Rpc.Codegen.TypeGenerators.MetadataTypes.get_exposed_metadata_fields/2` (call `AshRpc.Introspection.get_exposed_metadata_fields/2`, which it delegated to)

    * `AshTypescript.Rpc.ResultProcessor.normalize_value_for_json/1` (`AshRpc.ResultProcessor.normalize_primitive/2` does the same conversion)

    * `TypedController.Codegen.RouteConfigCollector.get_typed_controllers/0` (replaced by `manifest_routes_config/1`, internal now) and `TypedController.Codegen.collect_referenced_resources/1` (internal; route arguments can no longer be resources)

  * functions now `@doc false` (test seams, no longer public API; run `mix ash_typescript.codegen` or `AshTypescript.Codegen.Orchestrator` instead):

    * `AshTypescript.Codegen.generate_ash_type_aliases/1` and `generate_unified_resource_schema/2` (and `ResourceSchemas.generate_unified_resource_schema/2`), `AshTypescript.Codegen.FilterTypes.generate_filter_type/1`, `AshTypescript.Codegen.ZodSchemaGenerator.generate_zod_schema/3` and `AshTypescript.Codegen.ValibotSchemaGenerator.generate_valibot_schema/3`

  * changed public functions (all but `PayloadFormatter`'s are in codegen modules that are now internal):

    * `AshTypescript.Codegen.build_map_type/3` → `build_map_type/2`, which takes a decorated `%Ash.Info.Manifest.Type{}` and an optional field selection

    * `TypeMapper.build_union_type_from_members/1` and `build_union_input_type_from_members/1` take the union `%Ash.Info.Manifest.Type{}`, and `TypeMapper.generate_primitive_fields_union/1` → `generate_primitive_fields_union/2` (the union type and the member names)

    * `AshTypescript.TypeSystem.Introspection.named_type_definition/1` raises `ArgumentError` for a type missing from the manifest instead of resolving it from the module

    * `AshTypescript.Rpc.Codegen.TypeGenerators.InputTypes.generate_input_type/4` → `generate_input_type/3` (the `resource_lookup` argument is gone)

    * `SchemaCore.get_type/3` no longer takes an aggregate kind atom

    * `TypeMapper.map_route_result_type/2` and `map_channel_payload_type/2` → `/1`, taking an `%Ash.Info.Manifest.Type{}`

    * `AshTypescript.TypedChannel.PayloadFormatter.format_payload/3` → `format_payload/4` and `push_formatted/4` → `push_formatted/5`; both take the channel module first (after the socket, for `push_formatted/5`)

    * `AshTypescript.Rpc.Codegen.TypeGenerators.RestrictedSchema.get_schema_and_reference/4` → `get_schema_and_reference/3` (the schema name comes from the rpc_action's name), `PaginationTypes.generate_pagination_result_type/5` and `generate_conditional_pagination_result_type/5` take the rpc_action's name instead of its PascalCase form, and `MetadataTypes.generate_action_metadata_type/4` → `generate_action_metadata_type/3` (`action, rpc_action, rpc_action_name`: no resource, and the rpc_action's name instead of its PascalCase form)

    * `AshTypescript.Rpc.Codegen.TypeGenerators.MetadataTypes.exposed_metadata_fields/2` → `exposed_metadata_fields/1` (the rpc_action only)

    * `AshTypescript.Rpc.Codegen.TypescriptStatic.generate_imports/0,1` (keyword options) → `generate_imports/1` (the output file; the RPC file never imported zod or valibot, so `:skip_zod` / `:skip_valibot` are gone), and the arities without options are removed from `AshTypescript.Rpc.Codegen.generate_namespace_reexport_content/3,4` (now `/5`), `AshTypescript.Manifest.Decorator.decorate/1`, `HttpRenderer.render_execution_function/4`, `ChannelRenderer.render_execution_function/4`, `FunctionCore.build_execution_function_shape/4`, `AshTypescript.TypedController.Codegen.collect_route_zod_schemas/0`, `collect_route_valibot_schemas/0`, `get_routes_by_namespace/0` and `RouteRenderer.render_no_zod/1`

  * request errors a generated client never produces no longer carry `details.hint` (the "generated typescript file is not up to date" hint): `invalid_input_format`, `invalid_fields_type`, `invalid_pagination` (page not a map, unknown page keys), `duplicate_field`, `empty_fields_array`, `invalid_union_input` with several member keys, non-scalar `invalid_identity` / `invalid_get_by` values, `invalid_query_opts` for args combined with query options or `page` combined with `limit`/`offset`, and `unknown_error`. The hint text is set by `AshTypescript.RpcProfile.stale_client_hint/0`

* rpc: `input_field_formatter` is removed (the config key, `AshTypescript.input_field_formatter/0`, `AshTypescript.Rpc.input_field_formatter/0`, `AshTypescript.RpcMappingSource.input_formatter/0` and the installer entry). Request keys must be the client names the `output_field_formatter` produces, matched exactly. A leftover config key is ignored and triggers a compile-time warning (see the [upgrade guide](documentation/upgrading/upgrading-to-0.20.md#input_field_formatter-is-removed))

* rpc: a `metadataFields` entry that isn't the client name of a metadata field the action exposes is now an `unknown_metadata_fields` error (misses in `fields`, allowed names in `details.allowedFields`) instead of being dropped silently

* rpc: a sort or filter field name that isn't a client name of the resource now returns `unknown_field`, and an unknown filter operator `unknown_filter_operator`, instead of `unknown_error`

* rpc: each filter operator's value is cast to the field's type, as Ash casts filter values (`"2"` to `2` on an integer field, a date string to a date, an enum value to its atom). A value the type can't cast (a value that isn't in the enum, `"abc"` for an integer, a list or object for a string) now returns `invalid_filter_value` at the operator (`details.expected` "A value of the field's type") instead of a filter that matches nothing. A filter statement that is a boolean (the filter, a list entry, an `and`/`or`/`not` operand) is `invalid_filter`, like a string, number or `null`. The generated filter types already exclude these values, so generated clients only meet the errors with filters built from untyped data (see the [upgrade guide](documentation/upgrading/upgrading-to-0.20.md#filter-values-are-cast-to-the-field-s-type))

* rpc: a calculation selected in an aggregate's value, or under a field of a typed map or struct (in a calculation's, attribute's or generic action's value), is now `invalid_field_selection` ("Cannot load calculations of the value of %{fieldType} %{field}") instead of being silently missing from the result (see the [upgrade guide](documentation/upgrading/upgrading-to-0.20.md#calculations-inside-aggregate-and-typed-values-are-errors))

* rpc: embedded resources without the `AshTypescript.Resource` extension now have client names from the `output_field_formatter`. Their nested input keys must be those names, and any other key is `unknown_input`

* typed-controller: request keys are resolved per source. Query and body keys must be the argument's generated client name, and segment-name spellings outside the path are dropped. Path params resolve by segment name. An argument reached by more than one key or source is `ambiguous_param`

* typed-controller: nested input keys must be client names, and other keys are `unknown_input` with a `path`. Error `fields` / `vars.field` name the argument by its client name (`userId`, not `user_id`). All errors are reported in one 422

* typed-controller, typed-channel: `config :ash_typescript, :typed_controllers` and `:typed_channels` are removed. List the modules on the manifest module instead (`use AshTypescript.Manifest, otp_app: :my_app, typed_controllers: [...], typed_channels: [...]`, default `[]`); see the [upgrade guide](documentation/upgrading/upgrading-to-0.20.md#typed-controllers-and-channels-move-to-the-manifest-module). A leftover config key is ignored and triggers a compile-time warning. `AshTypescript.typed_controllers/0` and `AshTypescript.typed_channels/0` are removed

* typed-controller, typed-channel: typed controller and typed channel modules must be listed in those options. Codegen generates nothing for an unlisted module. An unlisted controller answers every request with a 500, and an unlisted channel pushes payloads unformatted and logs a warning. The manifest now depends on the listed modules at compile time, so they must not read the manifest at compile time (in an umbrella app, the manifest module must live in an app that compiles after them)

* codegen: the typed controller route set and the typed channel set come from the manifest (stored when it compiled). Code that changed `:typed_controllers` / `:typed_channels` at runtime to change codegen output must build a scoped manifest and use `AshTypescript.with_manifest/2`

* codegen: a `typescript_field_names/0` function on a resource is ignored, as it already was by the runtime. Resources take name overrides only from `field_names` / `argument_names` in the `typescript` section; `typescript_field_names/0` applies to types

* rpc: manifest compilation fails, with an error naming the entrypoint, the struct and the path, when an RPC action or typed query accepts or returns an untyped struct (`:struct` without `fields`: `instance_of` a plain struct, `instance_of` an Ash type such as an `Ash.TypedStruct`, or no constraints; or `:struct` with `fields: []` unless `instance_of` is an Ash type, so with no `instance_of` or a plain one) anywhere it can reach: arguments, accepted attributes, the return, the records of the action's resource and of exposed resources reached through relationships, embedded resources, union members, named types and exposed metadata. Use an `Ash.TypedStruct` (as the type itself, not through `instance_of`), a NewType over `:struct` with `fields` constraints, `instance_of` an Ash resource, or an unconstrained `:map` you build in the action. Plain structs with `typed_struct_fields/0` are rejected the same way

* typed-controller, typed-channel: compiling the manifest raises `Spark.Error.DslError` for a route argument, route `returns` or publication `returns` that is an untyped struct, naming the route or publication and the path, with the same alternatives

* rpc, typed-controller, typed-channel: the untyped-struct check also looks inside composite custom types (a `use Ash.Type` module whose `composite?/1` is true). A `composite_types/1` entry that is an untyped struct (`:struct` without `fields`, including `instance_of` an `Ash.TypedStruct`), at any depth, fails manifest compilation with the entry's name in the path (`returns → point`). Type the entry as the TypedStruct itself, a NewType over `:struct` with `fields`, `instance_of` an Ash resource, or an unconstrained `:map`. A `composite?/1` or `composite_types/1` that raises now fails manifest compilation, naming the type and the callback (`MyApp.Point.composite_types/1 raised: …`). Custom types that aren't composite aren't inspected. The `typed_struct_fields/0` function is no longer read, so field names declared only through it are no longer checked

* rpc: untyped data (an unconstrained `:map`, `{:array, :map}` or `:term` return, attribute, typed-map field or union member) is sent exactly as the action produced it and encoded by Jason. Nothing converts it any more: keyword lists, tuples, `Duration`s, resource structs, `Ash.TypedStruct`s and other structs are no longer turned into maps or strings, a `ForbiddenField` or `NotLoaded` inside untyped data is no longer turned into `null` (a forbidden or unloaded untyped attribute as a whole is still redacted or skipped), and an `Ash.Union` encodes as its value instead of `{member: value}`. A value Jason can't encode raises when the response is encoded: the RPC controller (`AshRpc.Plug`) answers 500, and an RPC channel crashes. The error message inspects the value, so private attributes not marked `sensitive?: true` show up in server logs. Callers of `AshRpc.run_action/4` that encode the result themselves get the raw structs. Convert the data in the action, or declare the type (the resource, an `Ash.TypedStruct`, a typed map). A resource selected whole as a typed field is still normalized

* rpc, codegen: every top-level request key goes through the `output_field_formatter`, `action`, `input` and `identity` included, and so do the filter connectives (`and`/`or`/`not`). Under `:pascal_case` or a custom formatter the generated clients send `Action`, `Input`, `Identity` and `And` (lifecycle hooks still receive the action name as their first argument). `AshTypescript.run_typed_query/4` sends formatted keys too. Under `:camel_case` and `:snake_case` nothing changes

* codegen, rpc: structured filter values (typed maps and structs, keywords, tuples, unions, declared custom types) take the type's input shape and client keys (nullable fields optional), which the server now maps back to internal names and casts; an unknown key is `unknown_input`, and a value the type rejects `invalid_filter_value`. Before, the values were typed with the output shape and the server passed their keys through, so client names failed or were silently dropped, and `eq` and `has` on a union, keyword or tuple matched nothing. Those that aren't declared custom types lose the ordering operators (`lessThan`, `greaterThan`, `lessThanOrEqual`, `greaterThanOrEqual`), which the server rejects as `unknown_filter_operator`. A value that is or contains a record (an embedded resource, an array of them, a calculation returning a record) only offers `isNil`, and union filter values leave out the members that are records (see the [upgrade guide](documentation/upgrading/upgrading-to-0.20.md#structured-filter-values-take-the-input-shape))

* rpc: a read action's metadata field whose client name equals a public field's fails manifest compilation with ash_rpc's "Client name collision in metadata of entrypoint" (`AshRpc.Manifest.NameCollisionError`) instead of ash_typescript's "Metadata field conflicts with resource field". Metadata of create, update and destroy actions is returned under its own `metadata` key and is no longer checked. Two inputs of an action with the same client name fail the same way ("Client name collision in action :create on MyApp.Todo: …") instead of with "Duplicate input field names found in RPC configuration." (the `VerifyUniqueInputFieldNames` verifier is removed)

* rpc: an identity with an extra key next to a valid identity's keys is `invalid_identity`, and `unknown_field` no longer names the resource (`Unknown field %{field}`, no `vars.resource`)

* codegen, rpc: compiling the manifest checks every name the generated code uses, wherever the manifest reaches it: client names (resource fields, action and calculation arguments, metadata, type fields, union members, route arguments), the function, const, type and schema names of RPC actions, typed queries, typed controller routes and typed channel events, and type aliases. Every problem is reported at once in one "Invalid generated names found." error, whose lines name the owner and the fix; it replaces the per-check messages ("Invalid field names found …", "Invalid metadata field names found …", "Invalid names found that contain question marks …", "Invalid names for TypeScript generation found.") and the `VerifyFieldNames`, `VerifyMapFieldNames`, `VerifyActionTypes` and `VerifyMetadataFieldNames` verifiers. What were compile warnings and codegen errors now fail the manifest compile, and names no check covered are reported: client names that aren't TypeScript identifiers, JavaScript reserved words in every generated function, const, type and schema name (an `rpc_action :delete`, a route `:new`, a typed query whose fields const is one, a `zod_schema_name "class"`; rename it, or set another `ts_fields_const_name`), and predefined TypeScript type names in type names. `field_names` may now map any raw name that isn't an identifier (`"attr-dash": "attrDash"`), and a name you set with an underscore before a digit is used as written (see the upgrade guide on [generated names](documentation/upgrading/upgrading-to-0.20.md#generated-names-are-checked-when-the-manifest-compiles) and [reserved function names](documentation/upgrading/upgrading-to-0.20.md#reserved-function-names-are-rejected))

* typed-controller: codegen fails for a route that would send a map, struct, union or resource argument in its URL (a path segment, or the query string of a GET route; arrays of scalars stay allowed in the query string)

* codegen: `type_mapping_overrides`, `zod_mapping_overrides` and `valibot_mapping_overrides` are removed. Declare the types in the manifest module's `custom_types` section (`scalar Mod, :string`, with `ts_type`, `zod` or `valibot` where needed); see the [upgrade guide](documentation/upgrading/upgrading-to-0.20.md#mapping-overrides-move-to-custom_types). A leftover config key is ignored and triggers a compile-time warning. `AshTypescript.type_mapping_overrides/0`, `AshTypescript.Rpc.zod_mapping_overrides/0` and `AshTypescript.Rpc.valibot_mapping_overrides/0` are removed

* typed-channel: `warn_on_missing_channel_returns` and `AshTypescript.warn_on_missing_channel_returns?/0` are removed. Every publication a typed channel declares needs a `returns` that is a typed map, checked when the manifest compiles; a missing `returns` is a compile error instead of a warning and an `unknown` payload type (see the [upgrade guide](documentation/upgrading/upgrading-to-0.20.md#publications-need-a-typed-map-returns))

* codegen: the `typescript_type_name/0` type callback is renamed `typescript_type/0`. Manifest compilation fails while a reachable type still exports the old name (see the [upgrade guide](documentation/upgrading/upgrading-to-0.20.md#typescript_type_name-0-is-now-typescript_type-0))

* codegen: an `Ash.Type.NewType` with fields (a typed map, an `Ash.TypedStruct`, a struct with `fields`) or over a union that exports `typescript_type/0` fails manifest compilation, aliased or not: "Mod exports `typescript_type/0`: remove it; its TypeScript is generated from its fields or members." Before, an unaliased one was typed with the callback's string in its resource's `ResourceSchema` and inline in its `AttributesOnlySchema`, so sub-field selection wasn't typed (see the [upgrade guide](documentation/upgrading/upgrading-to-0.20.md#typescript_type-0-on-newtypes-with-fields-is-rejected))

* codegen, rpc: map-like custom types (`storage_type :map`, or composite) must declare their fields (`typescript_fields/0`, a `custom_types` `map` entry, or `composite_types/1`), and can't declare a TypeScript type; until then, the manifest fails to compile where an RPC action, typed query, route or publication reaches the type, and elsewhere compiling it warns (an error under `--warnings-as-errors`) and codegen fails. Clients select their sub-fields (a bare selection is `requires_field_selection`), only declared keys are sent and accepted, and each is exported as an alias (plus `<Name>Input`, and with RPC output `<Name>TypedMapSchema`, the result schema result types reference) with a named zod/valibot schema (see the [upgrade guide](documentation/upgrading/upgrading-to-0.20.md#map-like-custom-types-declare-fields) and [Declared custom types are exported](documentation/upgrading/upgrading-to-0.20.md#declared-custom-types-are-exported))

* typed-controller, typed-channel: route arguments, route `returns` and publication `returns` must be plain data: a resource, embedded resource, union or recursive type is rejected at any depth, through NewTypes and declared custom types, when the manifest compiles. Route results and channel payloads send each typed map's declared fields only, under their client names (see the [upgrade guide](documentation/upgrading/upgrading-to-0.20.md#arguments-and-results-are-plain-data))

* codegen, rpc: `AshMoney.Types.Money`, `AshDoubleEntry.ULID` and the Ltree types are built-in declarations: Money is a map of `currency` and `amount`, selected by sub-field, and its alias is `{currency: string, amount: Decimal}`; a used Ltree type exports only the alias it uses (`AshPostgresLtreeFlexible` or `AshPostgresLtreeArray`), not both (`ULID` is unchanged). `AshUUID.UUID` is not built in: replace a `type_mapping_overrides` entry for it with `scalar AshUUID.UUID, :string` (see the [upgrade guide](documentation/upgrading/upgrading-to-0.20.md#money-ulid-ltree-and-ashuuid))

* codegen: the `AshTypescript.Codegen.SchemaFormatter` behaviour (implemented by the built-in Zod and Valibot generators, the only ones codegen runs) drops `mapping_overrides/0`, `third_party_types/0`, `ltree_array/0`, `ltree_union/0`, `null_schema/0`, `aggregate_types/0` and `atom_primitives/0` and gains `library/0`, `wrap_lazy/1` and `schema_type/1`. `AshTypescript.ErrorFormatter` is now `AshRpc.ErrorFormatter` (see the [upgrade guide](documentation/upgrading/upgrading-to-0.20.md#for-library-and-extension-authors))

* codegen: a project with typed controllers or typed channels and no `output_file` gets the shared types file (`types_output_file`, by default `assets/js/ash_types.ts`) when the routes or channels file uses a shared name, instead of re-exporting a file that was never generated (see the [upgrade guide](documentation/upgrading/upgrading-to-0.20.md#a-types-file-for-routes-only-projects))

* codegen: without `output_file`, the Zod and Valibot files contain no resource schemas and no named schemas of custom types that contain a resource or embedded resource, only the route schemas and the other custom-type schemas; before, they imported input types the types file doesn't declare and didn't compile when a resource was recursive (see the [upgrade guide](documentation/upgrading/upgrading-to-0.20.md#a-types-file-for-routes-only-projects))

* rpc: `validate_action` loads the record of an update or destroy action with the RPC action's `read_action`, so records that action hides are `not_found` (see the [upgrade guide](documentation/upgrading/upgrading-to-0.20.md#validation-no-longer-uses-ashphoenix))

* rpc: the generated channel functions push with the `timeout` and send the response to the `resultHandler` / `errorHandler` / `timeoutHandler` of the config `beforeChannelPush` returns, so the hook can set a default timeout (`return { ...config, timeout: config.timeout ?? 10000 }`) or wrap the handlers. Before, changes to them in the hook had no effect. The payload is still built from the caller's config. A hook that returns a config without the caller's handlers now drops them, so return `{ ...config, … }` (see [Lifecycle Hooks](documentation/features/lifecycle-hooks.md#what-beforechannelpush-can-change)) (see [the upgrade guide](documentation/upgrading/upgrading-to-0.20.md#beforechannelpush-sets-the-push-timeout-and-handlers))

* rpc: an `allowed_loads` / `denied_loads` entry that is neither a field name atom nor a `{field, [entries]}` pair (`[comments: :author]`, `["author"]`) fails the domain's compilation (`invalid list in :allowed_loads option: … is not a load path entry`, naming where it sits); before, it was dropped without a word, and ash_rpc now rejects it with a message that doesn't name the option

* rpc: an `allowed_loads` / `denied_loads` entry with an empty list (`[comments: []]`) fails the domain's compilation (`{:comments, []} at the top level has no entries: write :comments`); before, it was accepted, though ash_rpc read `denied_loads: [comments: []]` as denying nothing and `allowed_loads: [comments: []]` as forbidding `comments`, and now raises on both

* rpc: an `allowed_loads` / `denied_loads` entry with entries under an aggregate or a calculation that holds no resource, embedded resource or union (`[comment_count: [:x]]`) is reported as "contains invalid load paths", a warning when the manifest compiles (an error under `--warnings-as-errors`), and fails codegen; the nested entries were ignored before. Entries under an aggregate that returns an embedded resource are now checked against it

* codegen: on an action that supports both offset and keyset pagination, a page with only `limit` is typed as the page `config :ash, :default_page_type` selects (Ash's default `:offset`), read when codegen runs. Before, it was always typed as a keyset page, while Ash returns an offset page unless `default_page_type` is `:keyset` (see [Querying Data](documentation/guides/querying-data.md#keyset-cursor-based-pagination)) (see [the upgrade guide](documentation/upgrading/upgrading-to-0.20.md#a-page-with-only-limit-follows-default_page_type))

* docs: internal modules are hidden from the API docs (`@moduledoc false`) and are no longer public API: the codegen modules (`AshTypescript.Codegen` with its generators and helpers, `AshTypescript.Rpc.Codegen` and its submodules, the typed controller and typed channel codegen), `AshTypescript.FieldFormatter`, `AshTypescript.Helpers`, `AshTypescript.TypeSystem.Introspection`, `AshTypescript.CustomTypes`, the manifest's decorator and name checks, and the manifest, resource, typed controller and typed channel transformers and verifiers. Among the codegen modules only `AshTypescript.Codegen.Orchestrator` stays public: generate through it or `mix ash_typescript.codegen`. `AshTypescript.Manifest.run_verifiers/1`, `verify_for_domains/2`, `AshTypescript.RpcMappingSource.typed_query_entrypoint/1` and `AshTypescript.TypedController.RequestHandler.handle/4` are `@doc false` (see the [upgrade guide](documentation/upgrading/upgrading-to-0.20.md#for-library-and-extension-authors))

* typed-controller: a sent `null` (or a `""` that casts to `nil`) for a nilable route argument with a `default` now reaches the handler as `nil`; before, it got the default. Only an omitted argument gets the default, and a `null` for an `allow_nil?: false` argument answers 422 `required` (see the [upgrade guide](documentation/upgrading/upgrading-to-0.20.md#a-sent-null-no-longer-gets-the-default))

* codegen: `AshRpcError.path` is typed `Array<string | number>` (was `string[]`): the runtime sends array indexes as numbers (`["metadataHistory", 1]`). Code that typed a path as `string[]` needs widening (see the [upgrade guide](documentation/upgrading/upgrading-to-0.20.md#ashrpcerror-path-holds-array-indexes-as-numbers))

* codegen: the unsupported-type check ("Unsupported types found") also covers calculation arguments and tuple elements, so an app with an unmapped type there now gets a compile warning (an error under `--warnings-as-errors`) and a failing codegen (see the [upgrade guide](documentation/upgrading/upgrading-to-0.20.md#unsupported-types-in-calculation-arguments-and-tuples))

### Features:

* rpc: list reads whose pagination isn't required take `page: false`, which turns pagination off: the result is always a plain array, typed as one, also on a read with `paginate_by_default? true` (whose result without `page` the types still call an array). On a read whose pagination is required, `page: false` is a type error and the server returns `pagination_required`

* rpc: `allowed_loads` / `denied_loads` accept paths through union members (`content: [text: [:display_text]]`), for union attributes, calculations and aggregates and arrays of unions, checked at compile time and typed in the restricted schema. ash_rpc enforces them by the full path, member included. Unions are typed in their own union shape, with only the restricted members replaced; the old `__members` shape is gone

* codegen: `AshTypescript.with_manifest/2`, a test helper, runs a function with another manifest as the calling process's manifest (for tests that vary the formatter or the typed modules): everything in the calling process that reads the configured manifest uses it while the function runs (`AshTypescript.manifest/0`, codegen, typed controllers, typed channel payload formatting, and RPC requests and typed queries run without `manifest:`)

* codegen: `AshTypescript.Manifest.redecorate/2` re-decorates a manifest with another `output_formatter`, typed controller routes and typed channel publications included, for tests that pass the result with `manifest:` or `AshTypescript.with_manifest/2` (see [Testing with another formatter](documentation/advanced/field-name-mapping.md#testing-with-another-formatter))

* typed-channel: `AshTypescript.Manifest.Custom.typed_channels/1` returns the manifest module's `typed_channels:` list, sorted, including a listed channel none of whose publications was stored

* codegen: types can be exported under a TypeScript alias: `ts_alias` on a `custom_types` `scalar` entry (a string, or an MFA called with each use's constraints) or `map` entry, or a `typescript_type_alias/0` callback on the type. A `map` entry without fields opts an `Ash.Type.NewType` with fields (an `Ash.TypedStruct`, a typed map) into an exported alias with named zod/valibot schemas, and a `map` entry's `field` takes a `client_name` (see [Naming the Type](documentation/advanced/custom-types.md#naming-the-type))

### Improvements:

* codegen: result types reference a named map-like custom type's (or aliased field-bearing NewType's) result schema alias, `<Name>TypedMapSchema` (`MoneyTypedMapSchema`: its fields plus `__type` / `__primitiveFields`, named after its `__type: "TypedMap"` as `XResourceSchema` is after `"Resource"`), exported from the types file with RPC output, instead of repeating the shape at every resource schema field, array field (`MoneyTypedMapSchema & { __array: true }`), union member and generic action result. A type whose fields reach a non-embedded resource has none and stays inline. The types are unchanged, so field selection infers the same results. `<alias>TypedMapSchema` is reserved like `<alias>Input` (see [Generated TypeScript](documentation/advanced/custom-types.md#generated-typescript))

* codegen: identity and `getBy` values, and action metadata of typed maps, are typed as plain objects and no longer carry `__type` / `__primitiveFields` (see the [upgrade guide](documentation/upgrading/upgrading-to-0.20.md#declared-custom-types-are-exported))

* typed-channel: typed maps and structs nested in a channel payload type, in arrays too, are plain objects like the payload itself; before, they were typed with the `__type` / `__primitiveFields` field-selection markers of RPC output types

* codegen: optional properties of generated input types (action inputs, embedded and struct-argument input types, typed-map input fields, route input types and the route `query` object) are typed `?: T | undefined`, so values parsed by the generated Zod or Valibot schemas can be passed under `exactOptionalPropertyTypes`; `undefined` means omitted on the wire

* codegen: a hook context type (`rpc_action_hook_context_type`, …) types `hookCtx` in the config interfaces only when a hook of its kind is configured, as in the function configs; otherwise `hookCtx` is `Record<string, any>`, so a context type set without its hook no longer needs its module imported

* codegen: on an action with both offset and keyset pagination, the keyset branch of the `page` type takes `count` when the action is countable, and each branch marks the other's keys `never` (`after` / `before` on the offset branch, `offset` on the keyset branch), so mixing them is a TypeScript error

* typed-controller: codegen warns when the router mounts a listed route with another verb than its DSL method (a `route :x` without a method counts as GET), when the router doesn't mount a route (its helpers get an empty path), and, once, when no `router` is configured. The generated code follows the router's verb

* rpc: the `AshRpc.Error` impls for `AshAuthentication.Errors.AuthenticationFailed` and `InvalidToken` ship with `ash_rpc`, which declares `ash_authentication` as an optional dependency; ash_typescript no longer declares it

* typed-controller, typed-channel: route argument names, route result types and channel payload types are decorated in the manifest, so the names codegen emits and the names the runtime accepts and sends always agree

* codegen: warn about typed controller and typed channel modules of the app that aren't listed in the manifest module's `typed_controllers:` / `typed_channels:` option. Toggle with `config :ash_typescript, warn_on_unlisted_typed_modules: false` (default `true`)

* codegen: every client name codegen emits (resource fields, calculation arguments, action inputs, type fields, union members, metadata) is read from the same `custom.ash_rpc` decoration the RPC runtime uses, so generated names and the names the runtime accepts can't disagree. A name missing from the decoration raises during codegen instead of falling back to the formatter. A guard test keeps every other codegen module from reading `field_names`, `argument_names` or `typescript_field_names/0` directly

### Bug Fixes:

* codegen: `<resource>SortFields` leaves out calculations with a required argument, which the server rejects in `sort` (`unsortable_field`). The list now follows ash_rpc's own rule (`AshRpc.Introspection.sortable_field?/3`)

* typed controllers: a route helper throws a `TypeError` for a path param that is its whole segment, or a glob segment, of `""`, `"."` or `".."`, and a fetch function given one rejects without sending a request. Before, the value was sent encoded, and the browser (dot segments, `%2E` forms included) or Plug (empty segments) sent the request to another path: `providerPagePath({provider: ".."})` requested `/auth/`. The helpers call a new generated `pathSegment(name, value)` in place of `encodeURIComponent` for those params

* typed controllers: a route argument named `action`, `controller`, `_format` or starting with `_` (by client name or raw name) fails the manifest compile; before, the generated TypeScript offered it, the request handler dropped it, and with `allow_nil?: false` every request was a 422

* installer: `--inertia --bundler vite` no longer adds `phoenix_vite` before stopping with "Inertia currently only supports esbuild"

* rpc: a resource `type_name` that isn't a TypeScript identifier (`"Todo-Item"`) fails the manifest compile with "Invalid generated names found." and a line naming the resource; before, it compiled, and codegen failed with a misleading "Duplicate exported type names" error

* typed controllers: a route named by a JavaScript reserved word (`get :new`) compiles when it has no fetch function (a GET without `returns`, or any route under `typed_controller_mode: :paths_only`); before, the manifest compile rejected the fetch function name codegen never emits. The check goes by the DSL verb, and `typed_controller_mode` is now tracked with `compile_env`, so changing it recompiles the manifest. When the router's verb gives such a route a fetch function (`get :delete` mounted with `delete`), codegen fails naming the route instead of writing `function delete`

* typed controllers: a JSDoc `@see` tag names the referenced route's generated function (its path helper when it has no fetch function, `@see authPath`); before, it named a fetch function that might not exist (`@see auth`)

* rpc: an rpc_action's `read_action` naming no action of the resource, or an action that isn't a read, is a manifest compile error naming both; before, it compiled and every request failed at runtime. So is `read_action` on a read, create or generic rpc_action, where it did nothing

* rpc: `allowed_loads` / `denied_loads` on a generic action returning a resource are checked and typed against the returned resource, as the runtime enforces them; before, the paths were checked against the rpc_action's own resource and the generated `Fields` type ignored the restriction. The options on a generic action returning no records are a manifest compile error

* codegen: a generic action whose result is field-selectable requires `fields` in its generated function (`Fields extends XFields`); before, `fields` was optional (`| undefined = undefined`), though the runtime rejects a call without it. `fields: []` stays allowed by the types (the runtime rejects it as `empty_fields_array`)

* codegen: a typed query over a read with required pagination is typed as the page `run_typed_query/4` returns (offset, keyset, or either); before, it was typed as an array of records. A typed query over a read with optional pagination keeps the array type and also exports its page type as `<Name>PageResult`, for calls with `:page`

* codegen: a typed query's fields constant `satisfies UnifiedFieldSelection<XResourceSchema>[]`, the resource's own field selection; before, it satisfied the `Fields` type of the first rpc_action on the same Ash action, so with a restricted one (`denied_loads`, `enable_filter?: false`) the generated file didn't compile, and with none there was no check

* codegen: a nilable metadata field is typed `name: T | null` in the generated `<Action>Metadata` type; before, it was `name?: T`, though the runtime always sends a selected field, as `null` when the action didn't set it

* JSON manifest (`version` `"1.2"`): an action's `resource` is the resource's TypeScript type name, the key of `resources`; before, it was the module's last segment, so actions of a resource with another `type_name` (or a module named `…Resource`) couldn't be joined to `resources`. `pagination.required` is false when `supported` is false (a get action over a read with required pagination); before, it said `supported: false, required: true`

* typed controllers: routes of different controllers that generate the same names (two controllers with `get :index`) are a codegen error listing each name and its routes; before, the routes file declared `indexPath` twice and failed to compile. Codegen also fails on any other name a generated file would declare twice ("… declares these names more than once")

* typed channels: an event matching several publications of a resource (`publish :create` and `publish :update` with one `event:`) with different `returns` is a manifest compile error; identical `returns` stay allowed, and the `public?` warning checks every matching publication. Before, the first publication's `returns` typed and formatted them all, so the others' payloads were formatted down to `%{}`. `AshTypescript.TypedChannel.Info.find_publication/2` is now `find_publications/2`, returning every match

* typed controllers: an exception raised by a route handler is logged as an error with its stacktrace (and `crash_reason` metadata); before, the 500 left no trace. An exception with a `Plug.Exception` status below 500 (`plug_status: 404`) answers that status, logged at debug. Its message is sent only when `typed_controller_show_raised_errors` is `true`, as a 500's is; otherwise the message is the status's reason phrase (`"Not Found"`)

* typed controllers: a route argument's literal `default` is cast and constraint-checked at compile time (`default: "25"` on an `:integer` gives the handler `25`; an invalid default, or one that casts to `nil` on an `allow_nil?: false` argument, is a compile error), and a zero-arity function or `{m, f, a}` default is called on each request and its result cast and checked (a 500 if it fails). Before, the handler got the default as written: `"25"`, or the function itself

* typed controllers: a GET route helper sends an empty array argument as a bare `name=`, which the request handler reads as `[]` for an array argument; before, `[]` sent nothing, so a required array answered 422 `required` and a defaulted one got its default. A nilable GET query argument with a `default` is typed without `| null` (a `null` is omitted, so the server applies the default)

* typed controllers: a route named `:action` or `:call` is a compile error; before, its generated function replaced Phoenix's `action/2` / `call/2`, so every request to the controller ran that route

* typed controllers: a route mounted with PATCH and PUT at one path (what `resources … only: [:update]` mounts) generates one helper with the route's DSL verb; before, codegen failed with the multi-mount ambiguity error, whose advice (scope `as:`) couldn't fix it. That error now also names route-level `as:`

* typed controllers: glob routes (`get "/files/*path", …`) are supported: the route's argument (which must be `{:array, :string}`, a codegen error otherwise) takes the segments, and the helper encodes each and joins them with `/`; before, the helper returned `"/files/*path"` literally

* typed controllers: a path param whose name extends another param's (`/teams/:team/members/:team_member`) is interpolated whole in the route helper; before, `:team` was replaced inside `:team_member`, giving `…${path.team}_member`

* codegen: a filter on a calculation with arguments takes them under `input` in the generated `FilterInput` types (required when an argument is required), as the runtime does; before, there was no `input` key, so a typed filter on a calculation with a required argument always failed at runtime. Typed queries render a filter's `input` too, instead of raising

* codegen: valibot float bounds keep every digit (`v.gtValue(1.0e-11)`); before, they were rounded to ten decimals, so `greater_than: 1.0e-11` became `v.gtValue(0.0)`. Large bounds are written in exponent form as in zod (`v.ltValue(1.0e6)`)

* codegen: an array with `nil_items?: true` is typed `Array<T | null>` on input and output, with nullable item schemas; one with `remove_nil_items?: true` takes `null` items on input (types and schemas) and is `Array<T>` on output. Before, both rejected the `null` items Ash accepts. A resource field holding an array of embedded resources, typed maps or unions still types its selected items as non-null

* codegen: a `match` regex goes into zod/valibot schemas only when JavaScript reads it the same way; one it would read differently is left to the server and the schema says so in a comment (`/* match constraint checked on the server only: the x option */`). Before, the `x`, `u` and `U` options were dropped (so `~r/^ \d+ $/x` rejected `"123"`), `\z`, `\Z` and `\h` became literal letters, and an escaped `/` was escaped again into a syntax error in the schema file. `\A` and `\z` (without `m`) are now translated to `^` and `$`

* codegen: zod and valibot schemas for `:datetime`, `:utc_datetime(_usec)`, `:naive_datetime`, `:time(_usec)`, `:duration` and UUIDs accept exactly the strings Ash casts, the server's own serialized values included. Before, valibot rejected `"2024-01-01T10:00:00Z"` for `:datetime` and `"10:00"` for `:time`, zod rejected naive values, offsets (`+02:00`), signed or week durations (`-P1D`, `P1Y2M3W4D`) and non-RFC UUIDs, and valibot didn't check `:time_usec` or `:duration` at all. The date/time and duration schemas are now `z.string().regex(…)` / `v.pipe(v.string(), v.regex(…))` (one pattern per type family), UUIDs `z.guid()`

* codegen: a resource an input takes as a struct below the input's top level (in a typed map field, a NewType, a union member) or through an accepted attribute gets its `InputSchema` and zod/valibot schemas; before, they were referenced but never declared. A struct resource held only by another struct resource's attribute still isn't covered (it needs an ash_rpc change)

* manifest: an unmappable type in a typed controller route argument or `returns`, a typed channel publication's `returns`, or the base type of a `scalar` entry is reported when the manifest compiles ("Unsupported types found", with its location); before, it passed and codegen raised `unsupported type …` without a location

* codegen: generates the domains of the manifest, never the otp_app's. A manifest built with `domains:` gets its resource schemas, filter and sort types whatever the app's `:ash_domains` are; before, they were missing when its domains weren't the app's, and codegen raised `resource … not found in resource_lookup` when the app had other domains. Duplicate resource `type_name`s are now a manifest compile error over the manifest's resources (`Duplicate TypeScript type names found`), instead of a resource compile error over the app's domains

* codegen: a list read with `enable_sort?: false` or `enable_filter?: false` rejects a top-level `sort` or `filter` in its types (`sort?: never` / `filter?: never` in its `<Action>Config`), as documented; before, the generic `Config` parameter skipped TypeScript's excess-property check, so `listTodosNoSort({ sort: "-title" })` compiled and only failed at runtime with `sort_not_supported`

* codegen: a paginated read action with `required?: true` and no `default_limit` requires `page.limit` in its generated config; before, `limit` was optional, though the action has no limit to fall back on

* rpc: resources with `domain: nil` listed in a domain's `resources` block work in every action type: read, create and generic actions, and `validate_action`, run in the entrypoint's domain

* rpc: a calculation selected in a member of a union-valued calculation is loaded; before, it was missing from the result

* codegen: typed query filters render `intersects` on an array field as a list of its elements (`AshRpc.Introspection.filter_operator_value_type/2`), so structured elements get client names; before, each element was rendered as an untyped map with internal keys

* codegen: RPC namespace files re-export every name the main file exports for their actions: the `Fields` and `Infer…Result` types of create, update and generic actions, `Infer…Result` of the other generic actions, and `Metadata` types were missing. The JSON manifest no longer lists `filterInput` for get actions, whose config takes no `filter`

* codegen: a calculation with arguments that returns a type exporting `typescript_type/0` is typed as a calculation with its `args` in the resource schema; before, it was typed as the callback's string and couldn't be selected

* codegen: a load restriction through a calculation with arguments that returns a resource (`denied_loads: [self: [:user]]`, or `allowed_loads: [:self]`) keeps the calculation's `args` in the restricted schema; before, the calculation was typed like a relationship and `args` couldn't be passed

* codegen: a load restriction through an aggregate holding an embedded resource restricts the aggregate's attributes-only schema, as the unrestricted schema types it, instead of widening it to the embedded resource's full schema

* codegen: restricted schemas follow ash_rpc, which restricts loads, never attributes: a bare embedded or union attribute in `denied_loads` (`[:metadata]`), or a bare union member (`content: [:text]`), keeps its attributes in the types instead of disappearing; only the loads under it are denied

* codegen: under `allowed_loads`, an embedded attribute or union attribute the list doesn't name is typed with its attributes only (each resource member of a union too), so a calculation under it no longer type-checks where ash_rpc answers `load_not_allowed`. The same holds all the way down: where a restricted schema types a resource with its attributes only (a flat allowed relationship, embedded attribute or calculation), its union attributes' resource members get their attributes only too, instead of the full schema the shared `AttributesOnlySchema` gives them

* codegen: a restricted `has_many` / `many_to_many` keeps its nested query options (`page`, `filter`, `sort`) in the types, as ash_rpc accepts them; before, the restricted override dropped them

* codegen: typed-map return NewTypes (and typed-struct returns) use their `typescript_field_names` in the generated `Fields` and result types (for example `"isProcessed"`, not `"isProcessed?"`)

* codegen: `getBy` keys use the resource's `field_names`, and a mapped `getBy` field is no longer optional in the generated config

* codegen: action metadata names are used as written instead of being formatted again (this broke under `:pascal_case` / `:snake_case`, and under `:camel_case` for mapped names containing `_`)

* codegen: typed-query field constants name each nesting level against its own resource, and calculation arguments with the output formatter

* codegen: a `:struct` NewType without `instance_of` uses its `typescript_field_names` in TS types (Zod and Valibot already did); union members that are typed structs no longer reference the undefined `XTypedStructFieldSelection`

* codegen: relationship keys in `XFilterInput` and the filter field arrays use `field_names`

* codegen: relationships to resources without the `AshTypescript.Resource` extension are no longer emitted (resource schemas, field selection, filter types, restricted schemas, JSON manifest), since the runtime rejects them as `unknown_field`. Such resources used as struct arguments, and unexposed embedded resources, get no filter or sort types, and unexposed non-embedded resources get no `ResourceSchema` / `AttributesOnlySchema`

* codegen: decorating a manifest derives each resource's type name from the resource itself instead of reading the configured manifest module, so a manifest that isn't the configured one (or compiles first) gets its own names

* rpc: struct arguments whose `instance_of` is a resource without the `AshTypescript.Resource` extension accept the generated (output-formatted) keys; other keys are `unknown_input`

* rpc: a `:map_with_tag` union's tag key uses the member type's client name

* codegen: validation functions of `get_by` actions take and send `getBy`

* codegen: Zod and Valibot schemas of embedded resources are declared after the resource schemas they reference through union members, typed maps and named types, not only direct attributes and arrays

* codegen: Zod and Valibot schemas of recursive embedded resources (one that contains itself, through `{:array, :struct}` with `instance_of: __MODULE__`, or resources that contain each other) are lazy and cast to the resource's input type (`export const TaskNoteZodSchema = z.lazy(() => z.object({ … })) as z.ZodType<TaskNoteInputSchema>`, `v.lazy` and `v.GenericSchema<…>` in Valibot), and compile with or without `exactOptionalPropertyTypes`; before, they referenced themselves in their own initializer and didn't compile

* codegen: the Markdown manifest (`manifest_file`) has a blank line between a resource's function list and the next resource's heading

* codegen: action metadata types of embedded resources and unions are plain objects (`{createdBy: string, …}`, `{ text: … } | …`) instead of field-selection schemas with `__type` markers

* rpc: error `path` segments use the client names of the resource or type at that point, overrides included, and client-sent string segments are reported as sent instead of being formatted again

* rpc: for nested errors, `fields` and `vars.field` are named against the resource or type at the end of `path` instead of the root resource

* rpc: field-selection error paths and the dotted field name in `fields` use decorated client names, overrides included

* rpc: a generic action returning a `:struct` with `fields` and no `instance_of` is field-selectable like a typed map

* codegen: typed queries render every selection the runtime accepts: relationship envelopes in keyword or map form (`comments: %{filter: …, sort: …, page: …, limit: 2, fields: [:id]}` becomes `{ comments: { filter: …, sort: …, page: …, limit: 2, fields: ["id"] } }`), and fields, envelope keys, filters and sorts named by client-name strings (`["id", %{"user" => ["isActive"]}]`), which resolve as the runtime resolves them. Before, an envelope was written as Elixir `inspect` output or raised `ArgumentError`, and a string name raised `FunctionClauseError`. Structured filter values (union members, typed maps, keywords, tuples, untyped maps, arrays of them) render in the input shape the generated filter types take. Calculation arguments in a filter (`input`), which those types don't have, raise an `ArgumentError` naming the calculation

* codegen: every invalid typed query selection gets a readable line instead of the raw error tuple: sub-fields of a field without any ("Field 'title' at path [] does not support nested field selection"), relationship envelopes ("Relationship 'user' at path [] is to-one and does not accept query options", and lines for query options on a non-relationship, unknown query option keys, an invalid nested page, `args` combined with query options, `page` on an unpaginated relationship, `filter` / `sort` on a relationship that doesn't support it, `page` combined with `limit` / `offset`, and a negative `limit` / `offset`), an invalid entry in a typed field selection, and a field selection on a primitive

* codegen: a typed query's relationship `filter` and `sort` are checked when the manifest compiles, as the runtime checks them when it builds the relationship's query: an unknown filter key, a filter statement that isn't a map or list of them, an operator value the operator can't take, and a sort that isn't a string or list of names are reported as "Invalid filter for relationship 'comments' at path []: …" / "Invalid sort for …", a warning when the manifest compiles (an error under `--warnings-as-errors`), and fail codegen. Before, codegen raised "cannot render", or the request failed when it ran. A value the field's type can't cast (a tuple or a list for a string field) and a boolean filter are rejected there too

* codegen: typed query filters written as a list (of maps or a keyword list) render as `{ and: [...] }`, operators written as a keyword list as the map form, and a tuple field's value given as an Elixir tuple as the object of its element names (`{ latitude: 1.5, longitude: 2.5 }`); before, each raised "cannot render". A keyword field's value given as a keyword list (`options: %{eq: [priority: 1]}`) raises "cannot render"; write it as a map

* typed-controller: an omitted route argument with a `default` gets the default, whatever `allow_nil?`, like a create/update action argument; it was typed optional but answered 422

* verifiers: the "references action …, which does not exist on resource …" (rpc_action, typed query) and `field_names` "does not exist on resource …" lines name the resource without an `Elixir.` prefix

* codegen: under a non-default `output_field_formatter`, RPC result types use its key for `data` (`Data` under `:pascal_case`), the pagination generics index the config by its `page` key, paginated result types are inferred from its page keys (`Offset`, `After`, …), and a calculation's result is typed from the fields selected under its `fields` key (`Fields`); before, the generated file didn't compile, page results were typed as plain arrays and those calculations as `{}`

* codegen: without `run_endpoint` / `validate_endpoint` in config (or the `--run-endpoint` / `--validate-endpoint` options), the generated client calls the documented defaults `/rpc/run` and `/rpc/validate`; before, codegen raised `FunctionClauseError`. `AshTypescript.Codegen.Orchestrator.generate/2` reads `run_endpoint` / `validate_endpoint` from config when its options don't set them, as it does for the hooks; before, only the mix task read them

* rpc: `show_metadata: true` exposes all of the action's metadata fields, like leaving it unset; before, compiling the manifest raised `CaseClauseError`

* verifiers: the message for an rpc_action with both `get?` and `get_by` describes `get?` as the option for an action that returns at most one record; it said `get?` fetched by primary key, which it doesn't

* typed-controller: under `typed_controller_path_params_style: :args`, a path parameter whose client name is a JavaScript reserved word is bound as the name plus `Param` (`showItemPath(newParam: string)` for `/items/:new`); before, the generated function didn't compile

* installer: the RPC routes are always mounted at `/rpc/run` and `/rpc/validate`, whatever `run_endpoint` / `validate_endpoint` say (those keys only set the URL the generated client calls). Before, the paths were read from that config: a fresh install wrote empty paths because it wasn't set yet, and a `{:runtime_expr, …}` value crashed a rerun ([#102](https://github.com/ash-project/ash_typescript/pull/102) by [@thomasgarrett455](https://github.com/thomasgarrett455))

* installer: without `--bun` or `--inertia` (and without `--yes`), the installer asks whether to use Bun (for a framework with esbuild) and, where Inertia applies (a framework other than solid, with esbuild), whether to set it up, as documented; before, both were silently off

* installer: `--inertia` with no framework, with `--framework solid` or with `--bundler vite` stops the install with the error that names the conflict instead of being ignored, and an invalid `--framework` or `--bundler` stops it before anything is set up and before any later prompt (before, `--framework angular` first asked about the bundler, Bun and Inertia)

* installer: the bundler is asked for only when `phoenix_vite` is already set up (`assets/vite.config.mjs` exists); otherwise esbuild is used without asking, and the closing notice says how to rerun with `--framework <f> --bundler vite`. Before, Vite could be chosen at the prompt in a project without `phoenix_vite`, and the install went on to update an `assets/vite.config.mjs` nothing had created

* installer: `phoenix_vite` is added only when a supported `--framework` and `--bundler vite` are both given, and `--bundler=vite` counts like `--bundler vite`; `--bundler` without a framework stops the install with "--bundler needs a framework: pass --framework too, or leave --bundler out.". Before, `--bundler vite` alone added `phoenix_vite` and then set up esbuild, and `--bundler=vite` didn't add it

* installer: with an invalid `--framework` and `--bundler vite`, only the framework error is reported; before, a Vite rerun hint repeating the invalid framework came with it

* installer: typing `0` at the framework prompt picks "None"; before, it was rejected as an invalid choice

* rpc: the generated `*Channel` functions (actions and validations) return the push promise, so a throwing `beforeChannelPush` rejects it; before, the push wasn't returned and the error went unhandled

* codegen: the JSON manifest's `files` lists exactly the files codegen wrote; before, it listed `types` (and `typedChannels`) for files that weren't generated

* codegen: a typed channel listed in the manifest module none of whose declared events exist fails codegen with the channel's verifier error ("No publication with event … found on …"); before, codegen generated nothing for it and reported it as not listed in the manifest

* codegen: the Markdown manifest (`manifest_file`) has no `Generated:` date line, so `mix ash_typescript.codegen --check` doesn't fail, and the file doesn't change, on a new day

* rpc: `AshTypescript.run_typed_query/4`'s `typed_query_not_found` error suggests declaring a `typed_query` in a `resource` block of the domain's `typescript_rpc` section and has no stale-client hint; before, it named a nonexistent "typed_queries block"

* typed-controller: invalid routes (path parameters without an argument or with the wrong `allow_nil?`, structured arguments in the URL, ambiguous router mounts) fail `mix ash_typescript.codegen` with a Mix error, and `AshTypescript.Codegen.Orchestrator.generate/2` returns `{:error, message}` for them; before, they raised and the task crashed with a stacktrace

* typed-channel: a payload type name conflict across typed channels fails `mix ash_typescript.codegen` with a Mix error, and `AshTypescript.Codegen.Orchestrator.generate/2` returns `{:error, message}` for it; the message names, for each conflicting type, only the channels that declare it. Before, it raised and the task crashed with a stacktrace, and each type listed every channel with the event

* typed-controller: the missing-argument suggestion adds `allow_nil?: false` for a path parameter present at every mount, and the suggestions render tuple and module types with `inspect/1`; before, they suggested an argument the next check rejected, and a tuple type crashed codegen

* typed-controller: of a route mounted under several scopes, the mount whose scope has no `as:` gets the unprefixed names (`loginPath` next to `adminLoginPath`); before, its names were built from an empty prefix (`_login_path` under `:snake_case`)

* typed-controller: of a route mounted under several scopes, each scope's `as:` name is its prefix even when the names end alike (`adminLoginPath` and `superadminLoginPath` for `as: :admin` and `as: :superadmin`); before, the prefixes were found by comparing helper names character by character, which gave `loginPath` and `superLoginPath`

* typed-controller: the routes file imports the `import_into_generated` modules (deduplicated by `import_name` with `typed_controller_import_into_generated`, whose entry wins) in `:full` and `:paths_only` mode, so a route whose types use an imported custom type compiles; before, it never imported `import_into_generated`, and under `:paths_only` imported nothing. An `import_name` equal to a name the routes file declares now fails codegen ("… imports names that it also imports from … or declares")

## [v0.19.3](https://github.com/ash-project/ash_typescript/compare/v0.19.2...v0.19.3) (2026-10-24)




### Bug Fixes:

* rpc: return not_found when destroying a missing record by [@Torkan](https://github.com/Torkan)

* typed-channel: format payloads like RPC results and reject non-map payloads by [@Torkan](https://github.com/Torkan)

* codegen: declare type aliases for nested types, metadata and channel payloads by [@Torkan](https://github.com/Torkan)

* rpc: allow count in keyset-only pagination config when countable by [@Torkan](https://github.com/Torkan)

## [v0.19.2](https://github.com/ash-project/ash_typescript/compare/v0.19.1...v0.19.2) (2026-10-19)




### Bug Fixes:

* rpc: reject field selection on generic actions without returns by [@Torkan](https://github.com/Torkan)

## [v0.19.1](https://github.com/ash-project/ash_typescript/compare/v0.19.0...v0.19.1) (2026-10-12)




### Bug Fixes:

* rpc: stop inspecting internal error terms into error responses (CVE-2026-105283) by [@Torkan](https://github.com/Torkan)

## [v0.19.0](https://github.com/ash-project/ash_typescript/compare/v0.18.4...v0.19.0) (2026-10-03)




### Features:

* typed-controller: validate route field and identifier names for TypeScript by [@Torkan](https://github.com/Torkan)

* typed-controller: add returns for typed JSON route results by [@Torkan](https://github.com/Torkan)

### Bug Fixes:

* codegen: fail codegen on typed controller and channel verifier errors by [@Torkan](https://github.com/Torkan)

* codegen: use typescript_field_names mappings as-is and resolve named types outside the manifest by [@Torkan](https://github.com/Torkan)

## [v0.18.4](https://github.com/ash-project/ash_typescript/compare/v0.18.3...v0.18.4) (2026-09-29)




### Bug Fixes:

* codegen: keep nullability of arrays of embedded resources by [@Torkan](https://github.com/Torkan) [(#98)](https://github.com/ash-project/ash_typescript/pull/98)

* rpc: apply nested field selection inside typed map returns of generic actions by [@Torkan](https://github.com/Torkan) [(#98)](https://github.com/ash-project/ash_typescript/pull/98)

* allow field selection into arrays of typed maps nested in typed maps by linlogge [(#98)](https://github.com/ash-project/ash_typescript/pull/98)

## [v0.18.3](https://github.com/ash-project/ash_typescript/compare/v0.18.2...v0.18.3) (2026-09-25)




### Bug Fixes:

* convert pagination opts to keyword list by [@zachdaniel](https://github.com/zachdaniel)

* generate the AshAuthentication error protocol impls by [@Torkan](https://github.com/Torkan)

* respect output_field_formatter in generated config option names by [@Torkan](https://github.com/Torkan)

## [v0.18.2](https://github.com/ash-project/ash_typescript/compare/v0.18.1...v0.18.2) (2026-09-03)




### Bug Fixes:

* generate the AshAuthentication error protocol impls by [@Torkan](https://github.com/Torkan)

* respect output_field_formatter in generated config option names by [@Torkan](https://github.com/Torkan)

## [v0.18.1](https://github.com/ash-project/ash_typescript/compare/v0.18.0...v0.18.1) (2026-09-01)




### Bug Fixes:

* only find embedded resources from entrypoints by [@zachdaniel](https://github.com/zachdaniel)

* support map fields w/ no declared subfields by [@zachdaniel](https://github.com/zachdaniel)

## [v0.18.0](https://github.com/ash-project/ash_typescript/compare/v0.17.3...v0.18.0) (2026-08-31)

### Highlights:

Fuller context for the most significant changes in this release. The complete
commit-level record follows below.

#### Breaking

* typed-channel: broadcast payloads are now formatted with the `output_field_formatter` before reaching the client — `use AshTypescript.TypedChannel` intercepts the declared events and formats via `handle_out/3`, so the wire matches the generated payload types; the module must now also `use Phoenix.Channel` (compile warning otherwise) (#79)

* rpc: top-level `filter`/`sort`/`page` parameters now return `filter_not_supported`/`sort_not_supported`/`pagination_not_supported` errors when the action cannot honor them (non-list reads, disabled via `enable_filter?`/`enable_sort?`, or no pagination configured) instead of being silently dropped

* validation-schemas: the `AshTypescript.Codegen.SchemaFormatter` behaviour replaces the `custom_type_fallback/0` callback with `mapping_overrides/0`. Only affects out-of-tree formatter implementations; the two in-tree formatters (Zod, Valibot) are updated

#### Features

* rpc: nested relationship query options — paginate, filter, sort, and slice has_many/many_to_many loads inside field selection, with capability-gated TypeScript types and page-shaped results

* manifest-json: JSON manifest version 1.1 — new top-level `resources` object exposing per-relationship query capabilities (additive)

* codegen: `mix ash_typescript.codegen --output PATH` (alias `-o`) overrides the `output_file` config for a single run; a `.ts` path is used as the RPC file, anything else is treated as a directory (#65)

* validation-schemas: new `zod_mapping_overrides` / `valibot_mapping_overrides` config for controlling the schema generated for hand-rolled custom Ash types — the counterpart to `type_mapping_overrides`, and the only way to emit raw library syntax such as a Zod brand (#84)

* validation-schemas: new `zod_import_into_generated` / `valibot_import_into_generated` config injects user-authored imports into the generated schema files, so a mapping override can name a schema written in TypeScript (e.g. `"CustomZodSchemas.objectId"`) instead of an inline expression. Scoped per library rather than reusing `import_into_generated`, which targets the types and RPC files (#84)

#### Bug Fixes

* codegen: generated RPC action wrappers now type-check under `exactOptionalPropertyTypes: true` — the static `ActionConfig`/`ValidationConfig`/`ActionChannelConfig`/`ValidationChannelConfig` interfaces declare `| undefined` on their optional properties (#77)

* validation-schemas: hand-rolled custom Ash types now derive their schema from `Ash.Type.storage_type/1` instead of collapsing to a flat `z.string()`/`v.string()`. A custom type storing `:integer` previously generated a string schema that *rejected* its own valid values while the generated TypeScript type said `number`. `Ash.Type.NewType` was never affected — its constraints already flowed through (#84)

### Breaking Changes:

* rpc: nested query envelopes; strict top-level filter/sort/page by [@Torkan](https://github.com/Torkan)

* typed-controller: return route errors in the RPC error shape by [@Torkan](https://github.com/Torkan)

* errors: replace error `code` with `type` and keep placeholders client-resolvable by [@Torkan](https://github.com/Torkan)



### Features:

* validation-schemas: add schema mapping overrides for custom Ash types by [@Torkan](https://github.com/Torkan)

* codegen: add --output flag to override output_file for a single run (closes #65) by [@Torkan](https://github.com/Torkan)

* manifest-json: expose relationship query capabilities (manifest 1.1) by [@Torkan](https://github.com/Torkan)

* codegen: capability-gated types for nested relationship query options by [@Torkan](https://github.com/Torkan)

* manifest: decorate many-relationships with query capabilities by [@Torkan](https://github.com/Torkan)

* typed-controller: support array route arguments by [@Torkan](https://github.com/Torkan)

* manifest: add a Valibot Schema column to the Markdown manifest by [@Torkan](https://github.com/Torkan)

* typed-controller: apply Ash argument semantics and generate Valibot route schemas (CVE-2026-82732) by [@Torkan](https://github.com/Torkan)

* manifest: reject unmappable types and invalid rpc_action options at compile time by [@Torkan](https://github.com/Torkan)

* typed-channel: add independently toggleable publication warnings by [@Torkan](https://github.com/Torkan)

* installer: scaffold AshTypescriptManifest module and manifest config by [@Torkan](https://github.com/Torkan)

* manifest: precompute action classification, input maps and bulk strategy under Custom by [@Torkan](https://github.com/Torkan)

* manifest: add O(1) entrypoint lookup maps for RPC actions and typed queries by [@Torkan](https://github.com/Torkan)

* manifest: precompute runtime source-of-truth data under Custom decoration by [@Torkan](https://github.com/Torkan)

* manifest: decorate manifest with ash_typescript metadata under custom namespace by [@Torkan](https://github.com/Torkan)

* ash_api_spec: raise on non-public attrs in entrypoint accept lists by [@Torkan](https://github.com/Torkan)

* ash_api_spec: add type_lookup with strict get_type! lookup by [@Torkan](https://github.com/Torkan)

* ash_api_spec: add visibility options to include private fields in spec generation by [@Torkan](https://github.com/Torkan)

* add SpecCache with persistent_term for zero-cost spec reads by [@Torkan](https://github.com/Torkan)

* AshApiSpec: add convenience functions to Type and top-level module by [@Torkan](https://github.com/Torkan)

* AshApiSpec: hydrate union members with tag info and resolved types by [@Torkan](https://github.com/Torkan)

* populate entrypoint config from RPC DSL and use it in codegen by [@Torkan](https://github.com/Torkan)

* AshApiSpec: move actions from resources to top-level entrypoints by [@Torkan](https://github.com/Torkan)

* resolve type_ref in codegen and RPC runtime consumers by [@Torkan](https://github.com/Torkan)

* AshApiSpec: add overrides option and type_ref references for named types by [@Torkan](https://github.com/Torkan)

* ash-api-spec: add accessible_relationships and accepted_fields convenience functions by [@Torkan](https://github.com/Torkan)

* ash-api-spec: expand convenience API and adopt throughout codebase by [@Torkan](https://github.com/Torkan)

* rpc: add TypeIndex for pre-computed runtime type lookups by [@Torkan](https://github.com/Torkan)

* ash-api-spec: add resource lookup API and action-scoped generation by [@Torkan](https://github.com/Torkan)

* codegen: add AshApiSpec fast-path to FilterTypes and enforce resource_lookup by [@Torkan](https://github.com/Torkan)

* codegen: add AshApiSpec fast-path to ResourceSchemas and enforce resource_lookup by [@Torkan](https://github.com/Torkan)

* codegen: add %AshApiSpec.Field{} dispatch to TypeMapper and fix ensure_codegen_instance_of by [@Torkan](https://github.com/Torkan)

* codegen: generate AshApiSpec at entry point and thread resource_lookup to submodules by [@Torkan](https://github.com/Torkan)

* rpc: add %AshApiSpec.Resource{} fast path to FieldSelector by [@Torkan](https://github.com/Torkan)

* rpc: thread resource_lookups through runtime pipeline by [@Torkan](https://github.com/Torkan)

* rpc: persist resource lookups and add %Type{} dispatch for runtime type resolution by [@Torkan](https://github.com/Torkan)

* codegen: add %AshApiSpec.Type{} dispatch to TypeMapper and ResourceSchemas by [@Torkan](https://github.com/Torkan)

* ash-api-spec: add missing primitive types and fix type resolver edge cases by [@Torkan](https://github.com/Torkan)

* ash-api-spec: add reachability analysis, generator pipeline, and JSON serializer by [@Torkan](https://github.com/Torkan)

* ash-api-spec: add type resolver and builders by [@Torkan](https://github.com/Torkan)

* ash-api-spec: add struct definitions for API specification IR by [@Torkan](https://github.com/Torkan)

### Bug Fixes:

* typed-channel: format broadcast payloads with output_field_formatter (closes #79) by [@Torkan](https://github.com/Torkan)

* codegen: add | undefined to optional config props for exactOptionalPropertyTypes (closes #77) by [@Torkan](https://github.com/Torkan)

* typed-controller: gate unexpected handler return detail behind show_raised_errors (CVE-2026-82733) by [@Torkan](https://github.com/Torkan)

* typed-controller: reject colliding request params instead of silently merging by [@Torkan](https://github.com/Torkan)

* typed-controller: encode path params in generated route URLs (CVE-2026-82731) by [@Torkan](https://github.com/Torkan)

* rpc: redact ForbiddenField and NotLoaded in normalize_primitive (CVE-2026-82730) by [@Torkan](https://github.com/Torkan)

* rpc: reject non-scalar get_by values before trusted filter by [@Torkan](https://github.com/Torkan)

* rpc: reject non-scalar identity values before trusted filter by [@Torkan](https://github.com/Torkan)

* codegen: make restricted schemas restrict scalar loads by [@Torkan](https://github.com/Torkan)

* rpc: enforce load restrictions during field selection by [@Torkan](https://github.com/Torkan)

* rpc: stop minting atoms for typed struct field names (CVE-2026-77856) by [@Torkan](https://github.com/Torkan)

* rpc: stop unwrapping unknown structs into RPC error payloads by [@Torkan](https://github.com/Torkan)

* rpc: fail closed when a configured error handler crashes (CVE-2026-77950) by [@Torkan](https://github.com/Torkan)

* rpc: scope validate_action target lookup to the configured read_action by [@Torkan](https://github.com/Torkan)

* rpc: prevent atom-table exhaustion from client-supplied field names (CVE-2026-74837) by [@Torkan](https://github.com/Torkan)

* codegen: skip satisfies-widened undefined keys in InferResult by [@Torkan](https://github.com/Torkan)

* codegen: resolve leaf validation types by module before kind by [@Torkan](https://github.com/Torkan)

* rpc: serialize Ash.Type.Vector values as number arrays by [@Torkan](https://github.com/Torkan)

* codegen: add AshVector type alias for Ash.Type.Vector by [@Torkan](https://github.com/Torkan)

* typed-channel: emit grouped publication warnings to stderr by [@Torkan](https://github.com/Torkan)

* manifest: stop RPC config warnings failing --warnings-as-errors by [@Torkan](https://github.com/Torkan)

* mix: raise when npm install exits non-zero by [@Torkan](https://github.com/Torkan)

* installer: warn on a missing router and scaffold valibot config by [@Torkan](https://github.com/Torkan)

* codegen: support generation from an empty manifest by [@Torkan](https://github.com/Torkan)

* codegen: align pagination result types with runtime payloads by [@Torkan](https://github.com/Torkan)

* codegen: advertise the validation-channel function and centralize generated names by [@Torkan](https://github.com/Torkan)

* manifest: only advertise schema variants for actions that have one by [@Torkan](https://github.com/Torkan)

* typed-controller: export and advertise GET-route validation schemas by [@Torkan](https://github.com/Torkan)

* codegen: check and preview the manifests like any other artifact by [@Torkan](https://github.com/Torkan)

* codegen: attribute non-RPC resource references in the warning by [@Torkan](https://github.com/Torkan)

* rpc: resolve resources against scoped manifests during field processing by [@Torkan](https://github.com/Torkan)

* codegen: drive non-empty string schemas from allow_empty? constraints by [@Torkan](https://github.com/Torkan)

* codegen: correct type-level shapes for typed maps, keyset pages and channels by [@Torkan](https://github.com/Torkan)

* manifest: recompile the manifest module when its domains change by [@Torkan](https://github.com/Torkan)

* codegen: propagate array cardinality constraints by Rodolfo Torres

* codegen: restore @ashActionDef JSDoc tag via concrete action lookup by [@Torkan](https://github.com/Torkan)

* codegen: map Money/Ltree/ULID third-party types instead of falling back to any by [@Torkan](https://github.com/Torkan)

* test: respect explicit false for deadline_factor calc option by [@Torkan](https://github.com/Torkan)

* resource: validate map field names through NewType and array constraints by [@Torkan](https://github.com/Torkan)

* rpc: preserve false values when extracting plain map fields by [@Torkan](https://github.com/Torkan)

* guard typescript_field_names checks with Code.ensure_loaded?/1 by [@Torkan](https://github.com/Torkan)

* preserve false values when extracting plain map fields (#80) by [@vasspilka](https://github.com/vasspilka)

* reachability: traverse action returns and metadata types by [@Torkan](https://github.com/Torkan)

* resolve all dialyzer warnings in value_formatter and spec_cache by [@Torkan](https://github.com/Torkan)

* resolve rebase conflicts in codegen modules by [@Torkan](https://github.com/Torkan)

* handle type_ref in resource schema classification and action introspection by [@Torkan](https://github.com/Torkan)

* resolve dialyzer warning in generate_resource_lookup by [@Torkan](https://github.com/Torkan)

* remove dead code branch flagged by dialyzer in type_mapper by [@Torkan](https://github.com/Torkan)

* resolve dialyzer warnings by extracting array tuple clauses and removing dead fallbacks by [@Torkan](https://github.com/Torkan)

* rpc: use ActionIntrospection to determine input type for exports by [@Torkan](https://github.com/Torkan)

### Performance Improvements:

* use pre-computed resource_lookup instead of regenerating AshApiSpec inline by [@Torkan](https://github.com/Torkan)

## [v0.17.3](https://github.com/ash-project/ash_typescript/compare/v0.17.2...v0.17.3) (2026-04-30)




### Bug Fixes:

* perf: use persisted resource field names by [@Torkan](https://github.com/Torkan)

## [v0.17.2](https://github.com/ash-project/ash_typescript/compare/v0.17.1...v0.17.2) (2026-04-29)




### Bug Fixes:

* codegen: distinguish nullable from optional in zod and valibot schemas by Mike Wilson [(#70)](https://github.com/ash-project/ash_typescript/pull/70)

* codegen: sort enum values alphabetically in generated types by [@Torkan](https://github.com/Torkan)

### Performance Improvements:

* field_formatter: cache atom field name lookups per process by Mike Wilson [(#68)](https://github.com/ash-project/ash_typescript/pull/68)

## [v0.17.1](https://github.com/ash-project/ash_typescript/compare/v0.17.0...v0.17.1) (2026-04-15)




### Bug Fixes:

* generate correct validation schemas for AshMoney.Types.Money by [@Torkan](https://github.com/Torkan)

* preserve unconstrained map keys in action metadata by [@Torkan](https://github.com/Torkan)

* preserve unconstrained map keys in generic action output by [@Torkan](https://github.com/Torkan)

* camelize nested keys in read action typed map metadata by Mike Wilson [(#63)](https://github.com/ash-project/ash_typescript/pull/63)

## [v0.17.0](https://github.com/ash-project/ash_typescript/compare/v0.16.0...v0.17.0) (2026-03-29)




### Features:

* manifest: add valibot entries to JSON manifest by [@Torkan](https://github.com/Torkan)

* codegen: add typed sort fields with SortString utility type and array support by [@Torkan](https://github.com/Torkan)

* codegen: add isNil operator, expand aggregate filters, generate filter field arrays by [@Torkan](https://github.com/Torkan)

* valibot by [@directormac](https://github.com/directormac)

* add valibot to resolver and orchestrator by [@directormac](https://github.com/directormac)

* valibot generators by [@directormac](https://github.com/directormac)

### Bug Fixes:

* codegen: remove dead valibot import from generated RPC file by [@Torkan](https://github.com/Torkan)

* valibot: namespace export harcoded suffix by [@directormac](https://github.com/directormac)

* valibot: piped constraints by [@directormac](https://github.com/directormac)

* rpc: use load-through format for resource-returning calculations by [@Torkan](https://github.com/Torkan)

* codegen: distinguish resource from typed struct in return type classification by [@Torkan](https://github.com/Torkan)

* test: scope typed query const assertion to Typed Queries section by [@Torkan](https://github.com/Torkan)

* codegen: unwrap NewTypes before classifying return types for field selection by Mike Wilson

* delete vite/inertia combo as SSR didnt really work by Victor Batarse

* in prod if there was no manifest.json assets.deploy would crash with vite by Victor Batarse

* add csrf headers in all layouts by Victor Batarse

* colocated hooks on non react version by Victor Batarse

* on non-jsx framework caused crash by Victor Batarse

* esbuild versions CSS issues by Victor Batarse

## [v0.16.0](https://github.com/ash-project/ash_typescript/compare/v0.15.3...v0.16.0) (2026-03-23)


### Breaking Changes:

import_into_generated and typed_controller_import_into_generated file paths are now project-root-relative (e.g., "assets/js/hooks.ts") instead of JS-relative import paths (e.g., "./hooks")

### Features:

* codegen: exclude calculations with field?: false from generated types by [@Torkan](https://github.com/Torkan)

* typed-channel: auto-derive payload types from calculation transforms by [@Torkan](https://github.com/Torkan)

* rpc: verify actions and relationship read actions are public? by [@Torkan](https://github.com/Torkan)

* rpc: add machine-readable JSON manifest generation by [@Torkan](https://github.com/Torkan)

* typed-channel: detect payload type name conflicts across channels by [@Torkan](https://github.com/Torkan)

* typed-channel: add config accessors and orchestrator integration by [@Torkan](https://github.com/Torkan)

* typed-channel: add DSL, verifier, and codegen for typed channel event subscriptions by [@Torkan](https://github.com/Torkan)

* add typed_controller_base_path config for route URL prefixing by [@Torkan](https://github.com/Torkan)

* add HTTP verb shortcuts and positional method arg to typed controller DSL by [@Torkan](https://github.com/Torkan)

* add controller namespace support and simplify codegen orchestration by [@Torkan](https://github.com/Torkan)

* add multi-file codegen architecture and typed controller enhancements by [@Torkan](https://github.com/Torkan)

### Bug Fixes:

* test: use domain: nil for inline test resource not registered in a domain by [@Torkan](https://github.com/Torkan)

* bump minimum ash dep to >= 3.21.1 for field? support by [@Torkan](https://github.com/Torkan)

* rpc: unwrap Reactor.Error.Invalid.RunStepError to inner error by [@Torkan](https://github.com/Torkan)

* test: replace length/1 comparisons with empty list checks by [@Torkan](https://github.com/Torkan)

* test: use CodegenTestHelper instead of removed Rpc.Codegen API by [@Torkan](https://github.com/Torkan)

* codegen: generate Array<Record<string, any>> for {:array, :map} return types by [@barnabasJ](https://github.com/barnabasJ) [(#56)](https://github.com/ash-project/ash_typescript/pull/56)

* codegen: prefix unused actionName param with underscore when hooks disabled by [@Torkan](https://github.com/Torkan)

* test: add returns type to item_deleted publication to fix compile warning by [@Torkan](https://github.com/Torkan)

* codegen: resolve relative import paths correctly for parent directories by [@Torkan](https://github.com/Torkan)

* rpc: apply output formatter to channel field in channel functions by [@Torkan](https://github.com/Torkan)

* test: redirect typed_channels_output_file to tmp dir in codegen tests by [@Torkan](https://github.com/Torkan)

* typed-controller: default route method to nil instead of :get by [@Torkan](https://github.com/Torkan)

* use field formatter for channel handler fields by [@Torkan](https://github.com/Torkan)

## [v0.15.3](https://github.com/ash-project/ash_typescript/compare/v0.15.2...v0.15.3) (2026-02-21)




### Bug Fixes:

* sort RPC codegen output for deterministic TypeScript generation by [@Torkan](https://github.com/Torkan)

## [v0.15.2](https://github.com/ash-project/ash_typescript/compare/v0.15.1...v0.15.2) (2026-02-21)




### Bug Fixes:

* sort typed controller output for deterministic codegen by [@Torkan](https://github.com/Torkan)

## [v0.15.1](https://github.com/ash-project/ash_typescript/compare/v0.15.0...v0.15.1) (2026-02-21)




### Bug Fixes:

* restore method/module_name in spark formatter locals_without_parens by [@Torkan](https://github.com/Torkan)

* add typed_controller_path_params_style config option by [@Torkan](https://github.com/Torkan)

* codegen: check typescript_type_name before unwrapping NewTypes (#52) by [@Torkan](https://github.com/Torkan)

## [v0.15.0](https://github.com/ash-project/ash_typescript/compare/v0.14.4...v0.15.0) (2026-02-19)




### Features:

* add typed_controller_mode config for paths_only generation by [@Torkan](https://github.com/Torkan)

* generate query params and typed path helpers for TypedController routes by [@Torkan](https://github.com/Torkan)

* validate that path params have matching DSL arguments by [@Torkan](https://github.com/Torkan)

* typed-controller: validate route and argument names for TypeScript compatibility by [@Torkan](https://github.com/Torkan)

* add TypedController as standalone Spark DSL with argument extraction and type casting by [@Torkan](https://github.com/Torkan)

* controller-resource: normalize camelCase request params to snake_case by [@Torkan](https://github.com/Torkan)

* codegen: integrate controller resource route generation into mix task by [@Torkan](https://github.com/Torkan)

* add TypeScript route codegen with router introspection by [@Torkan](https://github.com/Torkan)

* add ControllerResource DSL extension with controller generation by [@Torkan](https://github.com/Torkan)

### Bug Fixes:

* codegen: check typescript_type_name before unwrapping NewTypes (#52) by [@Torkan](https://github.com/Torkan)

* prevent policy breakdown leak in Forbidden.Policy error responses by [@Torkan](https://github.com/Torkan)


## [v0.14.4](https://github.com/ash-project/ash_typescript/compare/v0.14.3...v0.14.4) (2026-02-14)




### Bug Fixes:

* rpc: add JSON-safe error serialization for policy breakdowns by [@Torkan](https://github.com/Torkan)

* zod: topologically sort resource schemas to fix declaration order by [@Torkan](https://github.com/Torkan)

## [v0.14.3](https://github.com/ash-project/ash_typescript/compare/v0.14.2...v0.14.3) (2026-02-11)




### Bug Fixes:

* codegen: scope always_regenerate to only apply with --dev flag by [@Torkan](https://github.com/Torkan)

## [v0.14.2](https://github.com/ash-project/ash_typescript/compare/v0.14.1...v0.14.2) (2026-02-10)




### Bug Fixes:

* rpc: ensure error responses are JSON-serializable by [@Torkan](https://github.com/Torkan)

* codegen: only export Config type for actions with optional pagination by [@Torkan](https://github.com/Torkan)

## [v0.14.1](https://github.com/ash-project/ash_typescript/compare/v0.14.0...v0.14.1) (2026-02-07)




### Bug Fixes:

* codegen: skip file writes when generated content is unchanged by [@Torkan](https://github.com/Torkan)

## [v0.14.0](https://github.com/ash-project/ash_typescript/compare/v0.13.2...v0.14.0) (2026-02-06)




### Features:

* codegen: add `always_regenerate` config to skip diff check by [@Torkan](https://github.com/Torkan)

### Bug Fixes:

* handle list input in ErrorBuilder.build_error_response/1 by Oliver Severin Mulelid-Tynes [(#48)](https://github.com/ash-project/ash_typescript/pull/48)

## [v0.13.2](https://github.com/ash-project/ash_typescript/compare/v0.13.1...v0.13.2) (2026-02-04)




### Bug Fixes:

* codegen: use field formatter more consistently by [@Torkan](https://github.com/Torkan)

## [v0.13.1](https://github.com/ash-project/ash_typescript/compare/v0.13.0...v0.13.1) (2026-02-04)




### Bug Fixes:

* codegen: use Mix.raise for clearer error output by [@Torkan](https://github.com/Torkan)

* verifiers: validate union member names for TypeScript compatibility by [@Torkan](https://github.com/Torkan)

* verifiers: skip field name validation when mapping exists by [@Torkan](https://github.com/Torkan)

## [v0.13.0](https://github.com/ash-project/ash_typescript/compare/v0.12.1...v0.13.0) (2026-02-01)




### Features:

* config: add developer experience configuration options by [@Torkan](https://github.com/Torkan)

* mix: handle multi-file output and manifest generation by [@Torkan](https://github.com/Torkan)

* codegen: add multi-file namespace output support by [@Torkan](https://github.com/Torkan)

* codegen: add markdown manifest generator by [@Torkan](https://github.com/Torkan)

* codegen: add JSDoc generator with configurable tags by [@Torkan](https://github.com/Torkan)

* codegen: add namespace resolution and domain grouping by [@Torkan](https://github.com/Torkan)

* dsl: add namespace, description, deprecated, and see options by [@Torkan](https://github.com/Torkan)

### Bug Fixes:

* codegen: fix TypeScript inference for NewType-wrapped unions by [@Torkan](https://github.com/Torkan)

* codegen: unwrap NewTypes in type discovery to find union members by [@Torkan](https://github.com/Torkan)

## [v0.12.1](https://github.com/ash-project/ash_typescript/compare/v0.12.0...v0.12.1) (2026-01-26)




### Bug Fixes:

* typed-queries: use satisfies for type-safe field constants by [@Torkan](https://github.com/Torkan)

* rpc: make tenant optional for non-multitenancy resources by [@Torkan](https://github.com/Torkan)

* don't expose exception messages for unknown errors by [@zachdaniel](https://github.com/zachdaniel)

## [v0.12.0](https://github.com/ash-project/ash_typescript/compare/v0.11.6...v0.12.0) (2026-01-17)




### Features:

* rpc: generate restricted schemas for allowed_loads actions by [@Torkan](https://github.com/Torkan)

* rpc: support first aggregates returning embedded resources and unions by [@Torkan](https://github.com/Torkan)

* rpc: add allowed_loads and denied_loads options for rpc_action by [@Torkan](https://github.com/Torkan)

* rpc: add enable_filter? and enable_sort? options for rpc_action by [@Torkan](https://github.com/Torkan)

## [v0.11.6](https://github.com/ash-project/ash_typescript/compare/v0.11.5...v0.11.6) (2026-01-13)




### Bug Fixes:

* rpc: prioritize direct headers and fetchOptions over lifecycle hook config by [@Torkan](https://github.com/Torkan)

## [v0.11.5](https://github.com/ash-project/ash_typescript/compare/v0.11.4...v0.11.5) (2026-01-08)




### Bug Fixes:

* codegen: discover embedded resources used as direct action arguments by [@Torkan](https://github.com/Torkan)

## [v0.11.4](https://github.com/ash-project/ash_typescript/compare/v0.11.3...v0.11.4) (2025-12-19)




### Bug Fixes:

* install: use find_module to locate router for custom module names by [@Torkan](https://github.com/Torkan)

## [v0.11.3](https://github.com/ash-project/ash_typescript/compare/v0.11.2...v0.11.3) (2025-12-17)




### Bug Fixes:

* types: add Duration struct support with ISO 8601 serialization by [@Torkan](https://github.com/Torkan)

## [v0.11.2](https://github.com/ash-project/ash_typescript/compare/v0.11.1...v0.11.2) (2025-12-09)




### Bug Fixes:

* rpc: simplify field mapping module selection with ActionIntrospection by [@Torkan](https://github.com/Torkan)

## [v0.11.1](https://github.com/ash-project/ash_typescript/compare/v0.11.0...v0.11.1) (2025-12-09)




### Bug Fixes:

* rpc: preserve empty arrays in JSON serialization (fixes #32) by [@Torkan](https://github.com/Torkan)

## [v0.11.0](https://github.com/ash-project/ash_typescript/compare/v0.10.2...v0.11.0) (2025-12-09)

### Breaking changes:

* All field mapping dsls and callbacks now require strings instead of atoms.
* Fields requested from calculations without arguments no longer need to be wrapped in `{fields: [...]}`


### Features:

* add VerifyActionTypes and VerifyUniqueInputFieldNames verifiers by [@Torkan](https://github.com/Torkan)

* add ResourceFields helper and extend Introspection by [@Torkan](https://github.com/Torkan)

* add FieldSelector for unified type-driven field selection by [@Torkan](https://github.com/Torkan)

* add ValueFormatter for unified type-aware value formatting by [@Torkan](https://github.com/Torkan)

### Bug Fixes:

* remove underscore in Zod schema name generation by [@Torkan](https://github.com/Torkan)

* cast struct inputs fully using Ash.Type by [@zachdaniel](https://github.com/zachdaniel)

* handle private arguments in action_inputs lookup by [@Torkan](https://github.com/Torkan)

* don't include private arguments in typescript codegen by [@zachdaniel](https://github.com/zachdaniel)

## [v0.10.2](https://github.com/ash-project/ash_typescript/compare/v0.10.1...v0.10.2) (2025-12-05)




### Bug Fixes:

* codegen: use field formatters for generated TypeScript config interfaces & rename hardcoded primaryKey fields to identity [@Torkan](https://github.com/Torkan)

## [v0.10.1](https://github.com/ash-project/ash_typescript/compare/v0.10.0...v0.10.1) (2025-12-04)




### Bug Fixes:

* rpc: consolidate field formatting and format error field names for by [@Torkan](https://github.com/Torkan)

* rpc: flatten multiple error responses by removing nested wrapper by [@Torkan](https://github.com/Torkan)

* test: generate TypeScript inline instead of reading from file by [@Torkan](https://github.com/Torkan)

## [v0.10.0](https://github.com/ash-project/ash_typescript/compare/v0.9.1...v0.10.0) (2025-12-04)

### Breaking Changes:

`primaryKey` input field for update & destroy rpc actions are now replaced by the more flexible `identities`-field


### Features:

* identities: add compile-time identity verification by [@Torkan](https://github.com/Torkan)

* identities: add identity-based record lookup for update/destroy actions by [@Torkan](https://github.com/Torkan)

### Bug Fixes:

* codegen: raise error instead of System.halt on generation failure by [@Torkan](https://github.com/Torkan)

## [v0.9.1](https://github.com/ash-project/ash_typescript/compare/v0.9.0...v0.9.1) (2025-12-01)




### Bug Fixes:

* struct-args: support Ash resources as struct action arguments by [@Torkan](https://github.com/Torkan)

## [v0.9.0](https://github.com/ash-project/ash_typescript/compare/v0.8.0...v0.9.0) (2025-11-30)




### Features:

* codegen: generate TypeScript types for get? and get_by actions by [@Torkan](https://github.com/Torkan)

* rpc: add compile-time verification for get options by [@Torkan](https://github.com/Torkan)

* rpc: implement get? and get_by runtime execution by [@Torkan](https://github.com/Torkan)

* rpc: add get?, get_by, and not_found_error? DSL options by [@Torkan](https://github.com/Torkan)

## [v0.9.0](https://github.com/ash-project/ash_typescript/compare/v0.8.4...v0.9.0) (2025-11-30)




### Features:

* codegen: generate TypeScript types for get? and get_by actions by [@Torkan](https://github.com/Torkan)

* rpc: add compile-time verification for get options by [@Torkan](https://github.com/Torkan)

* rpc: implement get? and get_by runtime execution by [@Torkan](https://github.com/Torkan)

* rpc: add get?, get_by, and not_found_error? DSL options by [@Torkan](https://github.com/Torkan)

## [v0.8.4](https://github.com/ash-project/ash_typescript/compare/v0.8.3...v0.8.4) (2025-11-25)




### Bug Fixes:

* codegen: support calculation fields in aggregates across all modules by [@Torkan](https://github.com/Torkan)

* rpc: respect allow_nil_input and require_attributes for input type optionality by [@Torkan](https://github.com/Torkan)

* support sum aggregates over calculations and discover calculation argument types by Oliver Severin Mulelid-Tynes [(#23)](https://github.com/ash-project/ash_typescript/pull/23)

## [v0.8.3](https://github.com/ash-project/ash_typescript/compare/v0.8.2...v0.8.3) (2025-11-24)




### Bug Fixes:

* improved error message for missing AshTypescript.Resource extension or missing typescript dsl-block
* add closing backticks on the code example for composite type field selection by Jacob Bahn [(#21)](https://github.com/ash-project/ash_typescript/pull/21)

## [v0.8.2](https://github.com/ash-project/ash_typescript/compare/v0.8.1...v0.8.2) (2025-11-20)




### Bug Fixes:

* codegen: export Infer*Result types from generated TypeScript by [@Torkan](https://github.com/Torkan)

## [v0.8.1](https://github.com/ash-project/ash_typescript/compare/v0.8.0...v0.8.1) (2025-11-20)




### Bug Fixes:

* test: remove URLs from argsWithFieldConstraints to fix parser issue by [@Torkan](https://github.com/Torkan)

* codegen: make nullable fields optional and fix spacing in input types by [@Torkan](https://github.com/Torkan)

* codegen: use get_ts_input_type for argument types in input schemas by [@Torkan](https://github.com/Torkan)

* Add default boolean values to config getters by zeadhani [(#20)](https://github.com/ash-project/ash_typescript/pull/20)

## [v0.8.0](https://github.com/ash-project/ash_typescript/compare/v0.7.1...v0.8.0) (2025-11-19)




### Features:

* add FieldExtractor module for unified tuple/keyword/map extraction by [@Torkan](https://github.com/Torkan)

### Bug Fixes:

* exclude struct union members with instance_of from primitiveFields by [@Torkan](https://github.com/Torkan)

* require wrapped format for union inputs with proper validation by [@Torkan](https://github.com/Torkan)

* add is_primitive_struct? check in result_processor by [@Torkan](https://github.com/Torkan) [(#17)](https://github.com/ash-project/ash_typescript/pull/17)

### Improvements:

* preserve TypedStruct instance_of for field name mappings by [@Torkan](https://github.com/Torkan)

* standardize RPC error structure with vars, path, fields, details by [@Torkan](https://github.com/Torkan)

* use bulk actions for update/destroy by [@zachdaniel](https://github.com/zachdaniel) [(#17)](https://github.com/ash-project/ash_typescript/pull/17)

* support `read_action` configuration by [@zachdaniel](https://github.com/zachdaniel) [(#17)](https://github.com/ash-project/ash_typescript/pull/17)

* better error handling & struct field selection in RPC by [@zachdaniel](https://github.com/zachdaniel) [(#17)](https://github.com/ash-project/ash_typescript/pull/17)

## [v0.7.1](https://github.com/ash-project/ash_typescript/compare/v0.7.0...v0.7.1) (2025-11-08)




### Bug Fixes:

* add missing resources to typescript_rpc in test setup to fix compile warnings by [@Torkan](https://github.com/Torkan)

## [v0.7.0](https://github.com/ash-project/ash_typescript/compare/v0.6.4...v0.7.0) (2025-11-08)




### Features:

* add configurable warnings for RPC resource discovery and references by [@Torkan](https://github.com/Torkan)

* add resource scanner for embedded resource discovery by [@Torkan](https://github.com/Torkan)

## [v0.6.4](https://github.com/ash-project/ash_typescript/compare/v0.6.3...v0.6.4) (2025-11-03)




### Bug Fixes:

* add reusable action/validation helpers, improve lifecycle hook types by [@Torkan](https://github.com/Torkan)

## [v0.6.3](https://github.com/ash-project/ash_typescript/compare/v0.6.2...v0.6.3) (2025-11-01)




### Bug Fixes:

* use type constraints in zod schema generation by [@Torkan](https://github.com/Torkan)

## [v0.6.2](https://github.com/ash-project/ash_typescript/compare/v0.6.1...v0.6.2) (2025-10-28)




### Bug Fixes:

* rpc: make fields parameter optional with proper type inference by [@Torkan](https://github.com/Torkan)

* rpc: improve type inference for optional fields parameter by [@Torkan](https://github.com/Torkan)

* rpc: generate optional fields parameter for create/update in TypeScript by [@Torkan](https://github.com/Torkan)

* rpc: make fields parameter optional for create and update actions by [@Torkan](https://github.com/Torkan)

## [v0.6.1](https://github.com/ash-project/ash_typescript/compare/v0.6.0...v0.6.1) (2025-10-27)




### Bug Fixes:

* codegen: deduplicate resources when exposed in multiple domains by [@Torkan](https://github.com/Torkan)

* codegen: fix mapped field names usage in typed queries by [@Torkan](https://github.com/Torkan)

## [v0.6.0](https://github.com/ash-project/ash_typescript/compare/v0.5.0...v0.6.0) (2025-10-21)




### Features:

* rpc: implement lifecycle hooks in TypeScript codegen by [@Torkan](https://github.com/Torkan)

* rpc: add lifecycle hooks configuration API by [@Torkan](https://github.com/Torkan)

* codegen: add configurable untyped map type by [@Torkan](https://github.com/Torkan)

* rpc: add custom error response handler support by [@Torkan](https://github.com/Torkan)

* rpc: add support for dynamic endpoint configuration via imported TypeScript functions by [@Torkan](https://github.com/Torkan)

* rpc: add typed query field verification at compile time by [@Torkan](https://github.com/Torkan)

* add type_mapping_overrides config setting by [@Torkan](https://github.com/Torkan)

* codegen: warn when resources have extension but missing from domain by [@Torkan](https://github.com/Torkan)

### Bug Fixes:

* add support for generic actions returning typed struct(s) by [@Torkan](https://github.com/Torkan)

## [v0.5.0](https://github.com/ash-project/ash_typescript/compare/v0.4.0...v0.5.0) (2025-10-13)




### Features:

* add action metadata support with field name mapping by [@Torkan](https://github.com/Torkan)

* add precise pagination type constraints to prevent misuse by [@Torkan](https://github.com/Torkan)

* add VerifierChecker utility for Spark verifier validation by [@Torkan](https://github.com/Torkan)

* support typescript_field_names callback in codegen by [@Torkan](https://github.com/Torkan)

* add map field name validation for custom types by [@Torkan](https://github.com/Torkan)

* add field_names & argument_names for mapping invalid typescript names to valid ones by [@Torkan](https://github.com/Torkan)

### Bug Fixes:

* apply field name mappings to Zod schemas for all field types by [@Torkan](https://github.com/Torkan)

* apply field name mappings in RPC request/result processing by [@Torkan](https://github.com/Torkan)

* apply field name mappings in TypeScript codegen by [@Torkan](https://github.com/Torkan)

* use mapped field names & argument names in codegen by [@Torkan](https://github.com/Torkan)

## [v0.4.0](https://github.com/ash-project/ash_typescript/compare/v0.3.3...v0.4.0) (2025-09-29)




### Features:

* Properly handle map without constraints, both as input and output. by [@Torkan](https://github.com/Torkan)

### Bug Fixes:

* Add verifier that checks that resources with rpc actions use by [@Torkan](https://github.com/Torkan)

* reject loading of relationships for resources without AshTypescript.Resource extension. by [@Torkan](https://github.com/Torkan)

* use __array: true for union types on resource schema by [@Torkan](https://github.com/Torkan)

* generate correct types for array union attributes. by [@Torkan](https://github.com/Torkan)

* For generic actions that return an untyped map, remove fields-arg by [@Torkan](https://github.com/Torkan)

### Improvements:

* add unique type_name verifier for AshTypescript.Resource by [@Torkan](https://github.com/Torkan)

* remove redundant path-tracking & cleanup of code in formatters. by [@Torkan](https://github.com/Torkan)

* remove redundant cast_input in color_palette.ex by [@Torkan](https://github.com/Torkan)

## v0.3.3 (2025-09-20)




### Improvements:

* run npm install automatically on installation by Zach Daniel

## v0.3.2 (2025-09-20)




### Bug Fixes:

* change installer config: --react -> --framework react by Torkild Kjevik

## v0.3.1 (2025-09-20)




### Improvements:

* add igniter install notices. by Torkild Kjevik

## v0.3.0 (2025-09-20)




### Features:

* add igniter installer by Torkild Kjevik

### Improvements:

* add rpc routes & basic react setup in installer by Torkild Kjevik

* use String.contains? for checking if rpc routes already exist by Torkild Kjevik

* Set default config in config.exs by Torkild Kjevik

## v0.2.0 (2025-09-17)




### Features:

* Add Phoenix Channel support & generation of channel functions. by Torkild Kjevik

### Bug Fixes:

* Only send relevant data to the backend. by Torkild Kjevik

### Improvements:

* prefix socket assigns with `ash_` by Torkild Kjevik

* Add timeout parameter to channel rpc actions. by Torkild Kjevik

## v0.1.2 (2025-09-15)




### Improvements:

* Use correct casing in dsl docs filenames. by Torkild Kjevik

## v0.1.1 (2025-09-15)




### Bug Fixes:

* Add codegen-callback for ash.codegen. by Torkild Kjevik

* update typespec for run_typed_query/4 by Torkild Kjevik

* Use correct name for entities in rpc verifier. by Torkild Kjevik

### Improvements:

* add support for AshPostgres.Ltree type. by Torkild Kjevik

* add custom http client support. by Torkild Kjevik

* build related issues, update ash by Zach Daniel

## v0.1.0 (2025-09-13)


### Features:

* Initial feature set
