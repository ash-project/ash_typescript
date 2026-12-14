<!--
SPDX-FileCopyrightText: 2025 Torkild G. Kjevik
SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>

SPDX-License-Identifier: MIT
-->

# Field Selection

Field selection is a core concept in AshTypescript that lets you precisely specify which data you need from your Ash resources.

## Why Field Selection?

- **Reduced payload size** - Only requested fields are returned
- **Better performance** - Ash only loads and processes requested data
- **Full type safety** - TypeScript infers exact return types based on selected fields
- **Explicit data requirements** - No over-fetching or under-fetching

## Basic Field Selection

### Simple Fields

```typescript
import { getTodo } from './ash_rpc';

const todo = await getTodo({
  fields: ["id", "title", "completed", "priority"],
  input: { id: "todo-123" }
});

if (todo.success) {
  // TypeScript knows exact shape:
  // { id: string, title: string, completed: boolean, priority: string }
  console.log(todo.data.title);
}
```

**Note**: There is no "select all" option. This is intentional to prevent over-fetching and ensure explicit data requirements for full type-safety.

## Nested Field Selection

### Relationships

Select fields from related resources:

```typescript
const todo = await getTodo({
  fields: [
    "id",
    "title",
    { user: ["name", "email", "avatarUrl"] }
  ],
  input: { id: "todo-123" }
});

if (todo.success) {
  console.log("Todo:", todo.data.title);
  console.log("Created by:", todo.data.user.name);
}
```

### Multiple Relationships

```typescript
const todo = await getTodo({
  fields: [
    "id",
    "title",
    {
      user: ["name", "email"],
      assignee: ["name", "email"],
      tags: ["name", "color"]
    }
  ],
  input: { id: "todo-123" }
});
```

### Deep Nesting

Select fields from nested relationships:

```typescript
const todo = await getTodo({
  fields: [
    "id",
    "title",
    {
      comments: [
        "id",
        "text",
        {
          author: [
            "name",
            { profile: ["bio", "avatarUrl"] }
          ]
        }
      ]
    }
  ],
  input: { id: "todo-123" }
});
```

## Calculations

### Basic Calculations

Request calculated fields computed by your Ash resource:

```typescript
const todo = await getTodo({
  fields: [
    "id",
    "title",
    "completionPercentage",  // Calculated field
    "timeRemaining"          // Calculated field
  ],
  input: { id: "todo-123" }
});
```

### Calculations Returning Complex Types

For calculations returning complex types (unions, embedded resources) without arguments, use nested syntax:

```typescript
const todo = await getTodo({
  fields: [
    "id",
    {
      relatedItem: ["article", { article: ["id", "title"] }]
    }
  ],
  input: { id: "todo-123" }
});
```

### Calculations with Arguments

Pass arguments to calculation fields:

```typescript
const todo = await getTodo({
  fields: [
    "id",
    {
      priorityScore: {
        args: { multiplier: 2.5, includeSubtasks: true },
        fields: ["score", "rank", "category"]
      }
    }
  ],
  input: { id: "todo-123" }
});
```

## Embedded Resources

### Basic Embedded Resources

```typescript
const todo = await getTodo({
  fields: [
    "id",
    { settings: ["theme", "notifications", "timezone"] }
  ],
  input: { id: "todo-123" }
});
```

### Embedded Arrays

```typescript
const todo = await getTodo({
  fields: [
    "id",
    { attachments: ["filename", "size", "url"] }
  ],
  input: { id: "todo-123" }
});

if (todo.success) {
  todo.data.attachments.forEach(attachment => {
    console.log(`${attachment.filename} (${attachment.size} bytes)`);
  });
}
```

### Typed Maps Containing Resources

Typed map fields (maps with declared `fields` constraints) whose members hold embedded resources or resource structs require nested selection for those members — a plain string selects only the map's primitive members:

```typescript
const todo = await getTodo({
  fields: [
    "id",
    // metadataReport is a typed map: { total: :integer, rows: array of embedded resources }
    { metadataReport: ["total", { rows: ["category", "priorityScore"] }] }
  ],
  input: { id: "todo-123" }
});
```

Selecting a composite member as a plain string (`{ metadataReport: ["total", "rows"] }`) is a TypeScript compile error — members holding resources need explicit field selection, exactly like embedded resources elsewhere.

## Map-Like Custom Types (Money and Others)

Since 0.19.4, a map-like custom type with declared fields (see
[Declaring Fields](../advanced/custom-types.md#declaring-fields-sub-field-selection))
can be selected bare or by sub-field. `AshMoney.Types.Money` declares its
fields out of the box (`currency` and `amount`).

```typescript
// Bare, as before: the whole value, typed with the type's bare TypeScript type
const bare = await listProducts({ fields: ["id", "price", "palette"] });
// price: Money | null, palette: CustomTypes.Palette | null

// By sub-field: only the selected declared fields
const nested = await listProducts({
  fields: ["id", { price: ["currency", "amount"], palette: ["primary"] }],
});
// price: { currency: string; amount: Decimal } | null
// palette: { primary: string } | null
```

The result type follows the selection: each selected sub-field is typed from its
declared type and nullability. `Decimal` is an alias of `string`. Selecting a
sub-field that isn't declared is a TypeScript error.

**What comes back:**

- A bare selection returns exactly what 0.19.3 returns: every key of the value
  (Money's `format_options` included).
- A sub-field selection returns only the selected declared fields, keyed by
  their client names, with values formatted as 0.20 formats them: decimals as
  strings (Money's `amount` is `"10.50"`), dates and times as ISO 8601 strings,
  atoms as strings. Selecting one sub-field returns only that one.

```jsonc
// fields: ["price"]
{ "price": { "currency": "USD", "amount": "10.50", "format_options": [] } }

// fields: [{ price: ["currency", "amount"] }]
{ "price": { "currency": "USD", "amount": "10.50" } }
```

The sub-field names are the client names the generated TypeScript shows, which
can differ from the keys of a bare value: a field declared with
`client_name: "accentColor"` is `accent` in a bare `storage_type :map` value
and `accentColor` in a sub-field selection.

**Where it works:** the same syntax selects such a type wherever it appears: an
attribute, a calculation, an aggregate, an array of the type (each element gets
the selected sub-fields), a field of a typed map or struct, a union member, an
embedded resource, through relationships, and in typed queries and actions with
`allowed_loads` / `denied_loads`. A NewType over such a type is selected like
the type itself. One selection object can mix these keys with relationships and
other complex fields:

```typescript
const products = await listProducts({
  fields: ["id", { price: ["amount"], vendor: ["name"] }],
});
```

**Errors:**

- An unknown sub-field (`{ price: ["nope"] }`) is an `unknown_map_field` error,
  or an `unknown_field` error when one of the type's declared fields has an
  explicit client name (as in 0.20).
- An empty sub-field list (`{ price: [] }`) is a `requires_field_selection`
  error.

### Calculations With Arguments

A calculation with arguments that returns such a type (or an array of it)
takes an optional `fields` list of sub-fields next to its `args`. Without
`fields` it returns the bare value as before:

```typescript
const products = await listProducts({
  fields: [
    "id",
    { priceIn: { args: { currency: "EUR" } } },                       // Money | null
    { discountedPrice: { args: { percent: 10 }, fields: ["amount"] } }, // { amount: Decimal } | null
  ],
});
```

An empty `fields` list is a `requires_field_selection` error, and unknown
sub-fields give the same errors as elsewhere.

### Generic Actions

A generic action that returns such a type (or an array of it) takes an optional
`fields` list of sub-fields. Without `fields`, or with `[]`, it returns the bare
value as before:

```typescript
const bare = await quotePrice({});                       // data: Money
const amount = await quotePrice({ fields: ["amount"] }); // data: { amount: Decimal }
```

### Moving to 0.20

0.20 accepts only the sub-field selection: a bare selection of such a type is a
TypeScript error and a `requires_field_selection` error there, and a generic
action or a calculation with arguments returning one needs `fields`. Switch your clients to the sub-field
selection while the server runs 0.19.4, then upgrade the server. See
[Moving to 0.20](../advanced/custom-types.md#moving-to-0-20).

## Union Types

For union type fields, select fields from specific union members:

```typescript
const todo = await getTodo({
  fields: [
    "id",
    {
      content: [
        "text",
        {
          textContent: ["text", "formatting"],
          imageContent: ["url", "caption"],
          videoContent: ["url", "thumbnail"]
        }
      ]
    }
  ],
  input: { id: "todo-123" }
});
```

See [Union Types](../advanced/union-types.md) for detailed union type handling.

## Load Restrictions

Actions can restrict which relationships/calculations clients can load using `allowed_loads` or `denied_loads`:

```typescript
// If action has: allowed_loads: [:user]
const result = await listTodosLimited({
  fields: ["id", "title", { user: ["name"] }]  // OK
  // { comments: ["text"] }  // Would fail - not in allowed_loads
});
```

See [RPC Action Options](../features/rpc-action-options.md) for configuring load restrictions.

## Common Patterns

### List vs Detail Views

```typescript
// List view: minimal fields
async function fetchTodoList() {
  return await listTodos({
    fields: ["id", "title", "completed", "priority"]
  });
}

// Detail view: full fields with relationships
async function fetchTodoDetail(id: string) {
  return await getTodo({
    fields: [
      "id", "title", "description", "completed", "priority",
      "dueDate", "createdAt", "updatedAt",
      {
        user: ["name", "email", "avatarUrl"],
        comments: ["id", "text", { author: ["name"] }],
        tags: ["name", "color"]
      }
    ],
    input: { id }
  });
}
```

### Reusable Field Definitions

Use `satisfies` with the generated fields type to check a selection where it is declared while keeping narrow result inference:

```typescript
import { listTodos, type ListTodosFields } from './ash_rpc';

const TodoFields = {
  basic: ["id", "title", "completed"] satisfies ListTodosFields,

  withUser: [
    "id", "title", "completed",
    { user: ["name", "email"] }
  ] satisfies ListTodosFields,

  full: [
    "id", "title", "description", "completed", "priority",
    {
      user: ["name", "email", "avatarUrl"],
      tags: ["name", "color"]
    }
  ] satisfies ListTodosFields
};

// Usage
const todos = await listTodos({ fields: TodoFields.withUser });
```

Selections also accept readonly arrays, so an `as const` constant works on its own: pass it as `fields`, spread it, or nest it inside another selection. It is checked where it is used rather than where it is declared:

```typescript
const USER_FIELDS = ["id", "name"] as const;
const PRICE_FIELDS = ["id", { price: ["currency", "amount"] }] as const;

const products = await listProducts({ fields: [...PRICE_FIELDS, "name"] });
const todos = await listTodos({
  fields: ["id", { user: USER_FIELDS }, { comments: ["id", { user: USER_FIELDS }] }],
});
```

### Conditional Field Selection

```typescript
type ViewMode = "list" | "grid" | "detail";

function getTodoFields(mode: ViewMode) {
  const baseFields = ["id", "title", "completed"];

  switch (mode) {
    case "list":
      return [...baseFields, { user: ["name"] }];
    case "grid":
      return [...baseFields, "priority", { tags: ["color"] }];
    case "detail":
      return [
        ...baseFields,
        "description", "priority", "dueDate",
        {
          user: ["name", "email"],
          comments: ["id", "text", { author: ["name"] }]
        }
      ];
  }
}
```

## Next Steps

- [Querying Data](querying-data.md) - Pagination, sorting, and filtering
- [Typed Queries](typed-queries.md) - Predefined field selections for SSR
- [RPC Action Options](../features/rpc-action-options.md) - Load restrictions
- [Union Types](../advanced/union-types.md) - Complex union type handling
- [Embedded Resources](../advanced/embedded-resources.md) - Embedded resource patterns
