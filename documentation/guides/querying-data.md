<!--
SPDX-FileCopyrightText: 2025 Torkild G. Kjevik
SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>

SPDX-License-Identifier: MIT
-->

# Querying Data

This guide covers pagination, sorting, and filtering when working with AshTypescript RPC actions.

## Pagination

AshTypescript supports both offset-based and keyset (cursor-based) pagination.

### Offset-based Pagination

Use offset and limit for traditional page-based pagination:

```typescript
import { listTodos } from './ash_rpc';

// First page
const page1 = await listTodos({
  fields: ["id", "title", "completed"],
  page: { offset: 0, limit: 20, count: true }
});

if (page1.success) {
  console.log("Total items:", page1.data.count);
  console.log("Items:", page1.data.results);
  console.log("Has more:", page1.data.hasMore);
}

// Second page
const page2 = await listTodos({
  fields: ["id", "title", "completed"],
  page: { offset: 20, limit: 20 }
});
```

**Response includes:**
- `type`: `"offset"`
- `results`: Array of items for the current page
- `limit`, `offset`: the page's limit and offset
- `count`: the total number of items, when the page asks for it (`count: true`) or the action's pagination is `countable: :by_default`; `null` otherwise. `count: true` on an action that isn't countable is an error.
- `hasMore`: Boolean indicating if more results exist

### Keyset (Cursor-based) Pagination

For better performance with large datasets. On an action that supports both offset and keyset, a page with only `limit` uses Ash's `default_page_type`, which is `:offset` unless you set `config :ash, default_page_type: :keyset`; once you pass `after` or `before`, the page is keyset. The generated types follow the same rule: codegen reads `default_page_type` when it runs and types a page with only `limit` as that page type, so set it in `config/config.exs`, not only in `config/runtime.exs`. The example below assumes `:keyset`:

```typescript
// First page
const page1 = await listTodos({
  fields: ["id", "title", "completed"],
  page: { limit: 20 }
});

// nextPage is a string | null (null on an empty page), so check it too
if (page1.success && page1.data.hasMore && page1.data.nextPage) {
  // Next page using 'after' cursor
  const page2 = await listTodos({
    fields: ["id", "title", "completed"],
    page: { after: page1.data.nextPage, limit: 20 }
  });
}
```

**Response includes:**
- `type`: `"keyset"`
- `results`: Array of items
- `limit`: the page's limit
- `after`, `before`: the cursors the page was requested with (`null` when not given)
- `previousPage`: Cursor for backwards pagination (the first item's cursor; `null` on an empty page)
- `nextPage`: Cursor for forwards pagination (the last item's cursor; `null` on an empty page)
- `count`: as for offset pages
- `hasMore`: Boolean indicating if more results exist

When the generated types can't tell which page type a call gets (an action that supports both, with a page that doesn't decide it), the result is the union of the two shapes. Narrow it on `type`:

```typescript
if (result.success) {
  if (result.data.type === "keyset") {
    console.log(result.data.nextPage);
  } else {
    console.log(result.data.offset);
  }
}
```

### When to Use Each Type

| Pagination Type | Use When | Advantages |
|----------------|----------|------------|
| **Offset** | Small/medium datasets, page numbers needed | Simple, direct page access |
| **Keyset** | Large datasets, infinite scroll | Consistent performance, no skipped items |

### Optional vs Required Pagination

Actions can have **required** or **optional** pagination:

```typescript
// Optional pagination - return type changes based on usage
const simpleResult = await listTodos({
  fields: ["id", "title"]
  // No page parameter - returns simple array
});

const paginatedResult = await listTodos({
  fields: ["id", "title"],
  page: { offset: 0, limit: 20 }
  // With page parameter - returns paginated response
});
```

TypeScript automatically infers the correct return type.

Pass `page: false` to turn pagination off: the result is always a plain array.

```typescript
const allTodos = await listTodos({
  fields: ["id", "title"],
  page: false
  // Always returns a simple array
});
```

When an action's pagination is required (`required?: true`), `page` is required and
the result is always a paginated response. If the action also sets no
`default_limit`, `page.limit` is required too. `page: false` is a type error there,
and the server rejects it with `pagination_required`.

The generated types assume a read without `page` returns an array. A read whose
pagination sets `paginate_by_default? true` returns a page instead, and the types
can't tell, because Ash's manifest doesn't record that option yet. Send `page`
explicitly (a page object, or `false`) and the result always has the shape the
types give it.

## Sorting

Sort results using typed sort strings with direction prefixes. AshTypescript generates per-resource sort field types, so your IDE autocompletes valid field names and catches typos at compile time.

### Type-Safe Sort Fields

For each resource, AshTypescript generates:
- A `{Resource}SortField` union type of all sortable field names
- A `{resource}SortFields` runtime const array for iteration

The list holds the fields the server accepts in `sort`: attributes, aggregates and calculations without required arguments (a sort string can't pass a calculation's arguments). A field whose type the data layer can't sort (an embedded resource on ETS, say) is still listed, since the manifest doesn't record that; the server rejects it with `unsortable_field`.

The `sort` parameter accepts `SortString<TodoSortField>` — a template literal type that allows bare field names or prefixed variants:

```typescript
// Sort by priority descending
const byPriority = await listTodos({
  fields: ["id", "title", "priority"],
  sort: "-priority"       // Type-checked: "priority" must be a valid TodoSortField
});

// Sort by created date ascending
const byDate = await listTodos({
  fields: ["id", "title", "createdAt"],
  sort: "+createdAt"      // Autocompleted by your IDE
});

// sort: "-nonExistent"   // TypeScript error: not a valid TodoSortField
```

**Sort syntax:**
- `fieldName` or `+fieldName`: ascending order
- `-fieldName`: descending order
- `++fieldName`: ascending, nulls first
- `--fieldName`: descending, nulls last

### Multiple Sort Fields

Pass an array for multi-field sorting:

```typescript
// Sort by priority (desc), then by title (asc)
const sorted = await listTodos({
  fields: ["id", "title", "priority"],
  sort: ["-priority", "+title"]   // Each element is type-checked
});
```

### Disabling Client-Side Sorting

Use `enable_sort?: false` when the server should control ordering:

```elixir
typescript_rpc do
  resource MyApp.Todo do
    # Standard action with sorting
    rpc_action :list_todos, :read

    # Server-controlled order - no client sorting
    rpc_action :list_ranked_todos, :read, enable_sort?: false
  end
end
```

When disabled:
- Passing `sort` is a TypeScript error (the config types it as `never`)
- A `sort` sent anyway is rejected with a `sort_not_supported` error (`details.reason: "disabled"`)
- Filtering and pagination remain available

```typescript
// With enable_sort?: false
const rankedTodos = await listRankedTodos({
  fields: ["id", "title", "rank"],
  filter: { status: { eq: "pending" } }, // Still available
  page: { limit: 20 }                    // Still available
  // sort: "-rank"                       // Type error
});
```

## Filtering

Filter results using type-safe filter objects.

### Basic Filters

```typescript
// Filter by completed status
const completedTodos = await listTodos({
  fields: ["id", "title", "completed"],
  filter: { completed: { eq: true } }
});

// Filter using "in" operator
const highPriorityTodos = await listTodos({
  fields: ["id", "title", "priority"],
  filter: { priority: { in: ["high", "urgent"] } }
});
```

### Comparison Operators

```typescript
// Find overdue tasks
const overdueTodos = await listTodos({
  fields: ["id", "title", "dueDate"],
  filter: {
    dueDate: { lessThan: new Date().toISOString() }
  }
});
```

**Available operators:**
- `eq`, `notEq`: Equals, not equals
- `in`: Value in array
- `greaterThan`, `greaterThanOrEqual`: Greater than (numbers, dates, strings)
- `lessThan`, `lessThanOrEqual`: Less than (numbers, dates, strings)
- `isNil`: Check for null/nil values (boolean)
- `contains`, `stringStartsWith`, `stringEndsWith`: Substring matching (strings)
- `has`: Array contains a value (array fields)

The exact operator set per field is derived from the field's type and generated into each resource's `FilterInput` type — your editor's autocomplete shows what's available. Note that `isNil` is not offered on fields that can never be nil, such as `count`/`exists`/`list` aggregates.

A calculation with arguments takes them under `input`, required when one of them is:

```typescript
const tasks = await listTasks({
  fields: ["id"],
  filter: { themeLabel: { eq: "themed", input: { theme: { color: "#336699", code: "code-a1" } } } },
});
```

A field whose value is a record, such as an embedded resource, an array of them, or a calculation returning a `Todo`, only offers `isNil`. A record sent in a filter is a new record, with its own generated id and defaults, so it never equals a stored one. Filter on an embedded resource's fields through an expression calculation (`calculate :category, :string, expr(metadata[:category])`). For a non-embedded resource, Ash's filter input can compare such a value only as a whole, which never matches, and can't reach the fields inside it. To filter on one of them, expose it as an expression calculation of its own that reaches the field through a relationship (`calculate :author_name, :string, expr(author.name)`), or filter through the relationship directly; an expression can't read fields through a calculation's returned record. Module calculations without an `expression/2` callback can only be filtered on by data layers that run them in Elixir, such as ETS; see Ash's [calculations guide](https://hexdocs.pm/ash/calculations.html).

### Logical Operators

```typescript
// AND: High priority AND not completed
const activePriority = await listTodos({
  fields: ["id", "title"],
  filter: {
    and: [
      { priority: { in: ["high", "urgent"] } },
      { completed: { eq: false } }
    ]
  }
});

// OR: Completed OR high priority
const completedOrPriority = await listTodos({
  fields: ["id", "title"],
  filter: {
    or: [
      { completed: { eq: true } },
      { priority: { eq: "high" } }
    ]
  }
});

// NOT: Exclude completed
const incomplete = await listTodos({
  fields: ["id", "title"],
  filter: {
    not: [{ completed: { eq: true } }]
  }
});
```

### Null Checks with isNil

Use `isNil` to filter for null or non-null values:

```typescript
// Find todos without a due date
const noDueDate = await listTodos({
  fields: ["id", "title"],
  filter: { dueDate: { isNil: true } }
});

// Find todos that have a due date set
const hasDueDate = await listTodos({
  fields: ["id", "title", "dueDate"],
  filter: { dueDate: { isNil: false } }
});
```

The `isNil` operator is available on nullable fields and accepts a boolean value.

### Filtering on Aggregates

Aggregates (count, sum, avg, etc.) are filterable just like regular fields:

```typescript
// Find todos with highly-rated comments
const popularTodos = await listTodos({
  fields: ["id", "title"],
  filter: {
    commentCount: { greaterThan: 10 }
  }
});
```

### Filtering on Relationships

```typescript
// Filter by related user's name
const johnsTodos = await listTodos({
  fields: ["id", "title", { user: ["name"] }],
  filter: {
    user: { name: { eq: "John Doe" } }
  }
});
```

### Filter Values

The server casts each operator's value to the field's type, as Ash casts
filter values: `"2"` on an integer field is `2`, a date string a date, and an
enum value its atom. A value the type can't cast is `invalid_filter_value` at
the operator, with `details.expected` "A value of the field's type": a
non-numeric string for an integer field, a list or object for a string field, a
value that isn't in the enum. A filter statement that is a boolean, string, number or
`null` (the filter itself, a list entry, or an `and`/`or`/`not` operand) is
`invalid_filter` at its path. The generated filter types already rule these
out, so a generated client only meets them through values built from untyped
data (an `any`, a cast).

```typescript
// status is an enum: "active" isn't one of its values
const result = await listTodos({
  fields: ["id"],
  filter: { status: { eq: "active" as any } }
});
// result.success === false, result.errors[0].type === "invalid_filter_value"
```

### Filtering on Structured Values

The value of `eq`, `notEq`, `in` and `has` on a typed map or struct, a
keyword, a tuple, a union or a map-like custom type takes the type's input
shape: its fields' client names, with nullable fields optional. These values
are plain objects, without the `__type` / `__primitiveFields` keys of result
types. The server maps the keys back to the attribute names and casts the
value as the same action input would be stored, so it matches the records
created with it. An unknown key is an `unknown_input` error, and a value the
type rejects (a constraint it breaks, a required field it lacks) is
`invalid_filter_value`. A union's value is a `{ member: value }` object, as in
union input; members that are embedded resources are left out, since a record
never equals a stored one.

```typescript
const todos = await listTodos({
  fields: ["id"],
  filter: {
    coordinates: { eq: { latitude: 59.9, longitude: 10.7 } },
    content: { eq: { note: "Call back" } }
  }
});
```

Ordering operators (`lessThan`, `greaterThan`, …) are only offered on map-like
custom types with declared fields (which can define their own ordering), not on
other typed maps, structs, keywords, tuples or unions. The server enforces the
same rules: an operator the type doesn't offer is `unknown_filter_operator`.

### Disabling Client-Side Filtering

Use `enable_filter?: false` when filtering should be server-controlled:

```elixir
typescript_rpc do
  resource MyApp.Todo do
    # Standard action with filtering
    rpc_action :list_todos, :read

    # Server applies filtering via action arguments
    rpc_action :list_recent_todos, :list_recent, enable_filter?: false
  end
end
```

When disabled:
- Passing `filter` is a TypeScript error (the config types it as `never`); the resource's `FilterInput` type is still generated for other actions
- A `filter` sent anyway is rejected with a `filter_not_supported` error (`details.reason: "disabled"`)

```typescript
// With enable_filter?: false - use action arguments instead
const recentTodos = await listRecentTodos({
  fields: ["id", "title"],
  input: { daysBack: 14 },  // Server-side filtering via argument
  sort: "-createdAt"        // Sorting still available
});
```

### Disabling Both Sorting and Filtering

```elixir
# Curated list with server-controlled order and filtering
rpc_action :list_curated_todos, :read,
  enable_filter?: false,
  enable_sort?: false
```

## Combining All Features

```typescript
const result = await listTodos({
  fields: ["id", "title", "priority", "dueDate", "completed"],
  filter: {
    and: [
      { completed: { eq: false } },
      { priority: { in: ["high", "urgent"] } }
    ]
  },
  sort: ["-priority", "+dueDate"],
  page: { offset: 0, limit: 20, count: true }
});

if (result.success) {
  console.log(`Showing ${result.data.results.length} of ${result.data.count}`);
}
```

## Custom Filtering with Action Arguments

For advanced filtering (text search, pattern matching), use action arguments:

```elixir
# In your Ash resource (Ash.Query.filter/2 is a macro — require it first,
# e.g. `require Ash.Query` at the top of the module)
read :read do
  argument :search, :string, allow_nil?: true

  prepare fn query, _context ->
    case Ash.Query.get_argument(query, :search) do
      nil -> query
      term -> Ash.Query.filter(query, contains(name, ^term) or contains(email, ^term))
    end
  end
end
```

```typescript
// Use action argument for text search
const results = await listUsers({
  fields: ["id", "name", "email"],
  input: { search: "john" },
  filter: { active: { eq: true } }  // Combine with standard filters
});
```

## Type Safety

### Filter Field Arrays

For each resource, AshTypescript generates runtime arrays and union types of all filterable field names:

```typescript
import type { TodoFilterField } from './ash_types';
import { todoFilterFields } from './ash_types';

// Runtime array for building dynamic filter UIs
todoFilterFields.forEach(field => {
  console.log(`Can filter by: ${field}`);
});

// Type-safe field reference
const field: TodoFilterField = "priority";  // Autocompleted by IDE
```

These include attributes, calculations, aggregates and relationships that are filterable on the resource.

### Filter Operators

All filter operators are fully type-safe:

```typescript
const result = await listTodos({
  fields: ["id", "title"],
  filter: {
    priority: { eq: "invalid" }  // TypeScript error if not valid enum value
  }
});
```

## Next Steps

- [Field Selection](field-selection.md) - Advanced field selection patterns
- [Typed Queries](typed-queries.md) - Predefined queries for SSR
- [RPC Action Options](../features/rpc-action-options.md) - Configure action behavior
- [Error Handling](error-handling.md) - Handle query errors
