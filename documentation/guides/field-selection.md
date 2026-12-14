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
  getBy: { id: "todo-123" }
});

if (todo.success) {
  // TypeScript knows exact shape:
  // { id: string, title: string, completed: boolean | null, priority: string | null }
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
  getBy: { id: "todo-123" }
});

if (todo.success) {
  console.log("Todo:", todo.data.title);
  console.log("Created by:", todo.data.user?.name); // a belongs_to is nullable unless allow_nil? false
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
  getBy: { id: "todo-123" }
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
  getBy: { id: "todo-123" }
});
```

### Relationship Query Options

A `has_many` or `many_to_many` relationship can take an object instead of a field list, to paginate, filter, sort or slice the related records. This works on any action that returns the resource:

```typescript
const todo = await getTodo({
  fields: [
    "id",
    {
      comments: {
        page: { limit: 20, offset: 0, count: true },
        filter: { rating: { greaterThan: 2 } },
        sort: "-rating",
        fields: ["id", "content", "rating"]
      }
    }
  ],
  getBy: { id: "todo-123" }
});

if (todo.success && todo.data) {
  const page = todo.data.comments; // a page, same shape as top-level pagination
  page.results; // Array<{ id, content, rating }>
  page.hasMore; // boolean
  page.count;   // number | null | undefined
}
```

| Key | Type | Available when |
|-----|------|----------------|
| `fields` | the relationship's field selection | always (required) |
| `filter` | the destination's filter type | the relationship is `filterable?` and the RPC action doesn't set `enable_filter?: false` |
| `sort` | a sort string or an array of them | the relationship is `sortable?` and the RPC action doesn't set `enable_sort?: false` |
| `page` | `{ limit, offset, count }` or `{ limit, after, before, count }` | the relationship's read action has pagination |
| `limit` / `offset` | numbers | always |

- The generated types only offer a key where it's available; anywhere else it is a TypeScript error.
- `page` and bare `limit`/`offset` are mutually exclusive: pick one.
- With `page`, the relationship's value becomes a page object (offset or keyset, the same shapes as [top-level pagination](querying-data.md#pagination)). Without `page`, `limit`, `offset`, `filter` and `sort` keep the plain array.
- Envelopes nest to any depth and respect `allowed_loads`/`denied_loads`.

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
  getBy: { id: "todo-123" }
});
```

### Calculations Returning Complex Types

For calculations returning complex types (unions, embedded resources) without arguments, use nested syntax. In a union, members that are resources or typed maps must be selected with nested syntax; only primitive members can be listed as strings. A union member's calculations and relationships are loaded too:

```typescript
const todo = await getTodo({
  fields: [
    "id",
    {
      relatedItem: [{ article: ["id", "title"] }]
    }
  ],
  getBy: { id: "todo-123" }
});
```

### Calculations with Arguments

Pass arguments to calculation fields. A calculation that returns a resource, typed map or union takes `args` and `fields`:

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
  getBy: { id: "todo-123" }
});
```

A calculation with arguments that returns a scalar takes only `args`; giving it `fields` is an `invalid_field_selection` error:

```typescript
const todo = await getTodo({
  fields: [
    "id",
    { filteredData: { args: { afterDate: "2024-01-01" } } }
  ],
  getBy: { id: "todo-123" }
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
  getBy: { id: "todo-123" }
});
```

### Embedded Arrays

```typescript
const todo = await getTodo({
  fields: [
    "id",
    { attachments: ["filename", "size", "url"] }
  ],
  getBy: { id: "todo-123" }
});

if (todo.success) {
  todo.data.attachments?.forEach(attachment => {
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
  getBy: { id: "todo-123" }
});
```

Selecting a composite member as a plain string (`{ metadataReport: ["total", "rows"] }`) is a TypeScript compile error — members holding resources need explicit field selection, exactly like embedded resources elsewhere.

Select only attributes under a typed map's or struct's fields. Ash can't load
through a map, so a calculation selected there (`{ rows: ["displayCategory"] }`)
is an `invalid_field_selection` error naming the field (`metadataReport.rows`,
`vars.fieldType` `"typed value"`), wherever the typed value sits: a
calculation's, an attribute's or a generic action's. The same holds for an
aggregate's value (`vars.fieldType` `"aggregate"`). The generated types still accept these
selections under typed-map fields and union-valued aggregates, so the error
only shows at runtime.

### Custom Types With Declared Fields

A custom type whose values are maps or structs (for example `AshMoney.Types.Money`, or a `storage_type :map` type with `typescript_fields/0`) is selected like a typed map:

```typescript
const tasks = await listTasks({
  fields: ["id", { price: ["currency", "amount"] }],
});
```

Selecting it bare (`"price"`) is a TypeScript compile error. See [Custom Types](../advanced/custom-types.md#selecting-fields).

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
  getBy: { id: "todo-123" }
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
    getBy: { id }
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

Give every array `satisfies ListTodosFields`, the shared base included. A plain `const baseFields = ["id", "title"]` widens to `string[]`, which the RPC functions don't accept as `fields`:

```typescript
import { type ListTodosFields } from './ash_rpc';

type ViewMode = "list" | "grid" | "detail";

function getTodoFields(mode: ViewMode) {
  const baseFields = ["id", "title", "completed"] satisfies ListTodosFields;

  switch (mode) {
    case "list":
      return [...baseFields, { user: ["name"] }] satisfies ListTodosFields;
    case "grid":
      return [...baseFields, "priority", { tags: ["color"] }] satisfies ListTodosFields;
    case "detail":
      return [
        ...baseFields,
        "description", "priority", "dueDate",
        {
          user: ["name", "email"],
          comments: ["id", "text", { author: ["name"] }]
        }
      ] satisfies ListTodosFields;
  }
}
```

Annotating the return type as `ListTodosFields` instead also compiles, but the result type then no longer follows the selected fields.

## Next Steps

- [Querying Data](querying-data.md) - Pagination, sorting, and filtering
- [Typed Queries](typed-queries.md) - Predefined field selections for SSR
- [RPC Action Options](../features/rpc-action-options.md) - Load restrictions
- [Union Types](../advanced/union-types.md) - Complex union type handling
- [Embedded Resources](../advanced/embedded-resources.md) - Embedded resource patterns
