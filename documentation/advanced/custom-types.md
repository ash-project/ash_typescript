<!--
SPDX-FileCopyrightText: 2025 Torkild G. Kjevik
SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>

SPDX-License-Identifier: MIT
-->

# Custom Types

AshTypescript supports custom Ash types with TypeScript integration. This guide covers how to create custom types and map dependency types to TypeScript.

## Creating Custom Ash Types

Create custom Ash types that map to TypeScript types:

### Basic Custom Type

```elixir
# 1. Create custom type in Elixir
defmodule MyApp.PriorityScore do
  use Ash.Type

  def storage_type(_), do: :integer
  def cast_input(value, _) when is_integer(value) and value >= 1 and value <= 100, do: {:ok, value}
  def cast_input(_, _), do: {:error, "must be integer 1-100"}
  def cast_stored(value, _), do: {:ok, value}
  def dump_to_native(value, _), do: {:ok, value}
  def apply_constraints(value, _), do: {:ok, value}

  # AshTypescript integration - specify the TypeScript type
  def typescript_type_name, do: "CustomTypes.PriorityScore"
end
```

```typescript
// 2. Create TypeScript type definitions in customTypes.ts
export type PriorityScore = number;

export type ColorPalette = {
  primary: string;
  secondary: string;
  accent: string;
};
```

```elixir
# 3. Configure custom type imports
# config/config.exs
config :ash_typescript,
  import_into_generated: [
    %{
      import_name: "CustomTypes",
      file: "./customTypes"
    }
  ]
```

```elixir
# 4. Use in your resources
defmodule MyApp.Todo do
  use Ash.Resource, domain: MyApp.Domain

  attributes do
    uuid_primary_key :id
    attribute :title, :string, public?: true
    attribute :priority_score, MyApp.PriorityScore, public?: true
  end
end
```

The generated TypeScript will automatically include your custom types:

```typescript
// Generated TypeScript includes imports
import * as CustomTypes from "./customTypes";

// Your resource types use the custom types
interface TodoFieldsSchema {
  id: string;
  title: string;
  priorityScore?: CustomTypes.PriorityScore | null;
}
```

## Built-In Third-Party Type Support

Some common third-party Ash types are mapped out of the box — no callback or override needed:

| Type module | Generated TypeScript |
|-------------|---------------------|
| `AshMoney.Types.Money` | `Money` alias (`{ amount, currency }`, with matching Zod/Valibot object schemas). Its fields `currency` and `amount` are built in, so it can also be [selected by sub-field](#declaring-fields-sub-field-selection) |
| `AshPostgres.Ltree` | `AshPostgresLtreeArray` / `AshPostgresLtreeFlexible` alias (depending on the `escape?` constraint) |
| `AshDoubleEntry.ULID` | `ULID` (string) alias |

Any other type module without a TypeScript mapping fails compilation with "Unsupported types found — AshTypescript cannot map them to TypeScript", listing each offender and its location. Fix it with one of the approaches below.

## Type Mapping Overrides

When using custom Ash types from dependencies (where you can't add the `typescript_type_name/0` callback), use the `type_mapping_overrides` configuration to map them to TypeScript types.

### Configuration

```elixir
# config/config.exs
config :ash_typescript,
  type_mapping_overrides: [
    {AshUUID.UUID, "string"},
    {SomeComplex.Custom.Type, "CustomTypes.MyCustomType"}
  ]
```

### Example: Mapping Dependency Types

```elixir
# Suppose you're using a third-party library with a custom type
defmodule MyApp.Product do
  use Ash.Resource,
    domain: MyApp.Domain,
    extensions: [AshTypescript.Resource]

  typescript do
    type_name "Product"
  end

  attributes do
    uuid_primary_key :id
    attribute :name, :string, public?: true

    # Type from a dependency - can't modify it to add typescript_type_name
    attribute :uuid, AshUUID.UUID, public?: true
    attribute :some_value, SomeComplex.Custom.Type, public?: true
  end
end
```

```elixir
# Configure the type mappings
config :ash_typescript,
  type_mapping_overrides: [
    # Map to built-in TypeScript type
    {AshUUID.UUID, "string"},

    # Map to custom type (requires defining the type in customTypes.ts)
    {SomeComplex.Custom.Type, "CustomTypes.MyCustomType"}
  ],

  # Import your custom types
  import_into_generated: [
    %{
      import_name: "CustomTypes",
      file: "./customTypes"
    }
  ]
```

```typescript
// customTypes.ts - Define the MyCustomType type
export type MyCustomType = {
  someField: string;
  anotherField: number;
};
```

**Generated TypeScript:**

```typescript
import * as CustomTypes from "./customTypes";

interface ProductResourceSchema {
  id: string;
  name: string;
  uuid: string;                        // Mapped to built-in string type
  someValue: CustomTypes.MyCustomType; // Mapped to custom type
}
```

### When to Use Each Approach

| Approach | Use When |
|----------|----------|
| `typescript_type_name/0` callback | You control the Ash type definition |
| `type_mapping_overrides` | The type is from a dependency you can't modify |

## Declaring Fields (Sub-Field Selection)

Since 0.19.4, a **map-like custom type** (`storage_type :map`, or a composite
type with `composite?/1` and `composite_types/1`) can declare its fields. A
type with declared fields can be selected two ways:

- **bare**, as before: `fields: ["palette"]` returns the whole value, exactly
  as 0.19.3 does (every key);
- **by sub-field**: `fields: [{ palette: ["primary"] }]` returns only the
  selected declared fields.

0.20 accepts only the sub-field selection. Declaring the fields on 0.19.4 lets
you switch your clients to it before you upgrade the server; see
[Moving to 0.20](#moving-to-0-20). The client side is described in
[Field Selection](../guides/field-selection.md#map-like-custom-types-money-and-others).

A map-like type without declared fields stays bare-only, as in 0.19.3.

### Where Fields Come From

Fields are read from the first of these sources that applies (the order 0.20
uses):

1. a `custom_type_fields` config entry, for types you can't modify;
2. `typescript_fields/0` on the type, for types you own;
3. built in, for `AshMoney.Types.Money`: `currency` (string) and `amount`
   (decimal), both non-null;
4. the type's `composite_types/1`, all non-null.

A NewType over a map-like custom type (`use Ash.Type.NewType, subtype_of:
MyApp.Palette`) inherits its subtype's fields: its own `custom_type_fields`
entry or `typescript_fields/0`, if it has one, else the subtype's sources 1 to
3, else the `composite_types/1` it delegates. Its own
`typescript_field_names/0` renames the inherited fields, over the subtype's
(except a config entry's fields, named by the entry only).

Declaring fields doesn't change the TypeScript type of a bare selection. The
type still needs one, as in 0.19.3: `typescript_type_name/0`, a
`type_mapping_overrides` entry, or Money's built-in `Money`. A NewType needs its
own, as in 0.19.3.

### A Type You Own

Add `typescript_fields/0` beside `typescript_type_name/0`:

```elixir
defmodule MyApp.Palette do
  use Ash.Type

  def storage_type(_), do: :map
  # cast_input/2, cast_stored/2, dump_to_native/2, ...

  # The TypeScript type of a bare selection, as before
  def typescript_type_name, do: "CustomTypes.Palette"

  # The declared fields, in 0.20's format
  def typescript_fields do
    [
      primary: [type: :string, allow_nil?: false],
      accent: [type: :string]
    ]
  end
end
```

### A Type You Don't Own

Declare the fields in config. The type keeps its bare TypeScript type from
`type_mapping_overrides`:

```elixir
# config/config.exs
config :ash_typescript,
  type_mapping_overrides: [
    {GeoLib.Coordinates, "CustomTypes.Coordinates"}
  ],
  custom_type_fields: [
    {GeoLib.Coordinates,
     [
       lat: [type: :float, allow_nil?: false],
       lng: [type: :float, allow_nil?: false],
       recorded_on: [type: :date],
       accuracy: [type: :decimal, client_name: "accuracyMeters"]
     ]}
  ]
```

A config entry takes precedence over the type's own declaration. See the
[Configuration Reference](../reference/configuration.md#custom-type-fields).

### Field Specs

Each field of a `custom_type_fields` entry or of `typescript_fields/0` is
`name: [type: …]` with these options:

| Option | Description |
|--------|-------------|
| `type` | Required. An Ash type with scalar values (see below) |
| `constraints` | The type's constraints (a keyword list) |
| `allow_nil?` | Whether the value can be `null` (default `true`) |
| `description` | A description (a string) |
| `client_name` | The field's name in the client, used as written (a TypeScript identifier) |

Keys a value has but the declaration doesn't list are left out of a sub-field
selection's result. A bare selection still returns them.

### Client Names

A sub-field is named, in requests and in the result:

1. for a `custom_type_fields` entry, by the field's `client_name`;
2. for `typescript_fields/0`, Money and `composite_types/1`, by the type's
   `typescript_field_names/0`, then (for `typescript_fields/0`) by the field's
   `client_name`;
3. otherwise by the `output_field_formatter` (`recorded_on` becomes
   `recordedOn`).

Only these names select a sub-field, as in 0.20, whatever the
`input_field_formatter`: with `accent` named `accentColor`,
`{ palette: ["accent"] }` is an `unknown_field` error. As in 0.20, an unknown
sub-field is `unknown_field` when one of the type's fields has an explicit client
name, and `unknown_map_field` otherwise. Client names apply to sub-field
selections only. A bare selection keeps its 0.19.3 keys: every key
formatted by the output formatter for a `storage_type :map` type, Money's keys
as they are.

### Declared Fields Must Be Scalars

A declared field must have a scalar type: strings, numbers, booleans, dates and
times, decimals, atoms, enums, scalar NewTypes, unconstrained `:map` or
`:term`, and arrays of these. A field whose type would need its own field
selection (a typed map or struct, a union, a resource, or another map-like
type) is a compile error naming the type and the field:

```
Invalid custom type field declarations found:

  • GeoLib.Coordinates
      - config :ash_typescript, custom_type_fields: field :area has a non-scalar type :map with fields

Declared fields of map-like custom types must have scalar types in 0.19.x
(a typed map, struct, union, resource or another map-like type needs its own
field selection). Use a scalar type, or remove the declaration: the type stays
selectable bare until 0.20.
```

A composite type with a non-scalar type among its `composite_types/1` declares
nothing and stays bare-only. Compiling the manifest warns about it ("… is a
composite type with non-scalar fields (…), so it stays selectable bare only in
0.19.x") instead of failing, since such a type compiled on 0.19.3.

### Compile-Time Checks

The manifest module checks the declarations when it compiles, and reports every
problem in one error, "Invalid custom type field declarations found:":

- a `custom_type_fields` entry that isn't `{Module, [field: [type: …]]}`, a
  second entry for one type, or an entry for a module that isn't a map-like
  custom type or a NewType over one (checked whether the manifest reaches the
  type or not);
- a `typescript_fields/0` result that isn't a non-empty keyword list of field
  specs, for a map-like type the manifest reaches (through a NewType too: the
  error then names the NewType and "typescript_fields/0 of" its subtype);
- a field without `type`, with an unknown or invalid option, declared twice,
  whose type isn't an Ash type, or whose type isn't scalar;
- a client name that isn't a TypeScript identifier, or that two fields share.

Money's built-in fields and `composite_types/1` are never errors, so an app that
compiles on 0.19.3 keeps compiling.

The manifest checks `custom_type_fields` when it compiles, like
`type_mapping_overrides`: after changing it, recompile (`mix compile --force`)
to have it checked.

### Moving to 0.20

To move from 0.19 to 0.20 without breaking clients that update later than the
server (web clients cached in browsers, apps whose server deploys first):

1. **Upgrade to 0.19.4.** Nothing changes for existing clients.
2. **Declare the fields** of every map-like custom type your clients select:
   `typescript_fields/0` beside `typescript_type_name/0` for your own types, a
   `custom_type_fields` entry for third-party types. Money needs nothing, and
   composite types declare theirs with `composite_types/1`.
3. **Switch your clients to the sub-field selection**
   (`{ price: ["currency", "amount"] }`) and deploy them. A sub-field selection
   returns the same data on 0.19.4 as on 0.20.
4. **Upgrade the server to 0.20** once no client sends a bare selection of
   these types any more: on 0.20 that is an error. Only server code changes:
   - remove `typescript_type_name/0` from every type whose fields you
     declared, composite types and NewTypes over these types included: 0.20
     generates their TypeScript type from the fields, and refuses to compile
     while a type it reaches still exports `typescript_type_name/0`;
   - drop the `type_mapping_overrides` entries of these types, composite types
     included (0.20 doesn't read that config);
   - move each `custom_type_fields` entry to a `map` entry in your manifest
     module's `custom_types` section:

     ```elixir
     custom_types do
       map GeoLib.Coordinates do
         field :lat, :float, allow_nil?: false
         field :lng, :float, allow_nil?: false
         field :recorded_on, :date
         field :accuracy, :decimal, client_name: "accuracyMeters"
       end
     end
     ```

   See the 0.20 upgrade guide for the rest of the upgrade, including the
   generated aliases that replace hand-written types such as
   `CustomTypes.Palette`.

## Validation Schemas for Custom Types

`type_mapping_overrides` and `typescript_type_name/0` control the generated
**TypeScript type**. They do not affect the generated **Zod/Valibot schema** —
that is resolved separately, and has its own set of options.

### Prefer `Ash.Type.NewType`

A type built with `Ash.Type.NewType` needs nothing at all. Its declared
constraints flow into both the TypeScript type and the validation schema, for
scalars, maps, arrays, and unions alike:

```elixir
defmodule MyApp.Score do
  use Ash.Type.NewType, subtype_of: :integer, constraints: [min: 1, max: 100]
end
```

```typescript
score: z.number().int().min(1).max(100).nullable().optional(),
```

This is the recommended approach whenever you can express your type this way.

### Hand-Rolled Types Derive From Storage

A type built with `use Ash.Type` casts through arbitrary code, so its shape
can't be inspected. AshTypescript derives a schema from `storage_type/1`:

| `storage_type/1` | Generated Zod |
|------------------|---------------|
| `:integer` | `z.number().int()` |
| `:float` | `z.number()` |
| `:boolean` | `z.boolean()` |
| `:string`, `:ci_string`, `:atom` | `z.string()` |
| `:uuid`, `:binary_id` | `z.uuid()` |
| `:date` | `z.iso.date()` |
| `:time`, `:time_usec` | `z.string().time()` |
| `:naive_datetime`, `:utc_datetime`, `:utc_datetime_usec` | `z.iso.datetime()` |
| `:decimal`, `:binary` | `z.string()` |
| `:map`, `:jsonb` | `z.record(z.string(), z.any())` |
| `{:array, inner}` | `z.array(<inner>)` |
| anything else | `z.any()` |

This is permissive but never wrong: a `:map`-storage type validates as a record
rather than as its precise object shape. Use an override below if you need
precision.

### Schema Mapping Overrides

For hand-rolled types, or types from a dependency, set the schema directly:

```elixir
config :ash_typescript,
  zod_mapping_overrides: [
    {SomeLib.ObjectId, ~s{z.string().brand<"ObjectId">()}}
  ],
  valibot_mapping_overrides: [
    {SomeLib.ObjectId, "v.string()"}
  ]
```

The two lists are independent — a type with a Zod override but no Valibot
override keeps its storage-derived Valibot schema. Overrides also take
precedence over the built-in third-party mappings.

### Referencing a Schema You Wrote

An override can name a schema authored in TypeScript instead of an inline
expression. Because the generated schema files import only their validation
library, you must also declare the import, or the generated code will reference
an undefined name:

```elixir
config :ash_typescript,
  zod_mapping_overrides: [{SomeLib.ObjectId, "CustomZodSchemas.objectId"}],
  zod_import_into_generated: [
    %{import_name: "CustomZodSchemas", file: "assets/js/customZodSchemas.ts"}
  ]
```

```typescript
// assets/js/customZodSchemas.ts — yours to maintain
import { z } from "zod";
export const objectId = z.string().min(3).brand<"ObjectId">();
```

```typescript
// ash_zod.ts — generated
import { z } from "zod";
import * as CustomZodSchemas from "./customZodSchemas";

export const createTaskZodSchema = z.object({
  customId: CustomZodSchemas.objectId.nullable().optional(),
});
```

These keys are separate from `import_into_generated`, which targets the types
and RPC files. Keeping them separate stops unrelated modules from being pulled
into the schema files, where they could create import cycles.

> #### No schema callback {: .info}
>
> There is deliberately no ash_typescript-specific callback for validation
> schemas. Third-party types can't be expected to implement one, so commonly
> used official Ash libraries are supported in-tree, and everything else uses a
> `NewType` or config.

### Choosing an Approach

| Approach | Use When |
|----------|----------|
| `Ash.Type.NewType` with constraints | You control the type and it fits the NewType model — covers the type *and* the schema |
| Storage-derived default | The type is hand-rolled and a permissive schema is acceptable |
| `zod_mapping_overrides` / `valibot_mapping_overrides` | You need precision or raw library syntax (brands, `.refine()`) |
| `zod_import_into_generated` / `valibot_import_into_generated` | The override should reuse a schema you maintain in TypeScript |

## Untyped Map Type Configuration

By default, AshTypescript generates `Record<string, any>` for map-like types without field constraints. You can configure this to use stricter types.

### Configuration

```elixir
# config/config.exs
config :ash_typescript,
  # Default - allows any value type (more permissive)
  untyped_map_type: "Record<string, any>"

  # Stricter - requires type checking before use
  # untyped_map_type: "Record<string, unknown>"

  # Custom - use your own type definition
  # untyped_map_type: "MyCustomMapType"
```

### What Gets Affected

This configuration applies to all map-like types without field constraints:

- `Ash.Type.Map` without `fields` constraint
- `Ash.Type.Keyword` without `fields` constraint
- `Ash.Type.Tuple` without `fields` constraint
- `Ash.Type.Struct` without `instance_of` or `fields` constraint

**Maps with field constraints are NOT affected** and will still generate typed objects.

### Type Safety Comparison

**With `Record<string, any>` (default):**

```typescript
// More permissive - values can be used directly
const todo = await getTodo({ fields: ["id", "customData"] });
if (todo.success && todo.data.customData) {
  const value = todo.data.customData.someField;  // OK - no error
  console.log(value.toUpperCase());              // Runtime error if not a string!
}
```

**With `Record<string, unknown>` (stricter):**

```typescript
// Stricter - requires type checking before use
const todo = await getTodo({ fields: ["id", "customData"] });
if (todo.success && todo.data.customData) {
  const value = todo.data.customData.someField;     // Type: unknown
  console.log(value.toUpperCase());                 // ❌ TypeScript error!

  // Must check type first
  if (typeof value === 'string') {
    console.log(value.toUpperCase());               // ✅ OK
  }
}
```

### When to Use Each Option

| Option | Use When |
|--------|----------|
| `Record<string, any>` | Maximum flexibility, working with dynamic data, backward compatibility |
| `Record<string, unknown>` | Maximum type safety, new projects, catching potential runtime errors at compile time |

## Custom Type Imports

Import custom TypeScript modules into the generated code:

```elixir
config :ash_typescript,
  import_into_generated: [
    %{
      import_name: "CustomTypes",
      file: "./customTypes"
    },
    %{
      import_name: "MyAppConfig",
      file: "./myAppConfig"
    }
  ]
```

This generates:

```typescript
import * as CustomTypes from "./customTypes";
import * as MyAppConfig from "./myAppConfig";
```

### Import Configuration Options

| Option | Type | Description |
|--------|------|-------------|
| `import_name` | `string` | Name to use for the import (e.g., `CustomTypes`) |
| `file` | `string` | Relative path to the module file (e.g., `./customTypes`) |

## Next Steps

- [Field Name Mapping](field-name-mapping.md) - Map invalid field names to TypeScript
- [Configuration Reference](../reference/configuration.md) - All configuration options
- [Troubleshooting](../reference/troubleshooting.md) - Common issues and solutions
