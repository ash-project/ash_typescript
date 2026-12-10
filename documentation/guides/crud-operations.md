<!--
SPDX-FileCopyrightText: 2025 Torkild G. Kjevik
SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>

SPDX-License-Identifier: MIT
-->

# CRUD Operations

This guide covers Create, Read, Update, and Delete operations using AshTypescript-generated RPC functions.

## Overview

All CRUD operations follow a consistent pattern:
- Field selection using the `fields` parameter
- Type-safe input/output based on your Ash resources
- Explicit error handling with `{success: true/false}` return values
- Support for relationships and nested field selection

## List/Read Operations

### List Multiple Records

```typescript
import { listTodos } from './ash_rpc';

const todos = await listTodos({
  fields: ["id", "title", "completed", "priority"],
  filter: { completed: { eq: false } },
  sort: ["-priority", "+createdAt"]
});

if (todos.success) {
  console.log("Found todos:", todos.data);
}
```

### Get Single Record

There are two ways to expose a single-record read. With `get_by`, the RPC action looks the record up by the listed fields of any read action, and the generated function takes them as `getBy`:

```elixir
# In the domain's typescript_rpc block
rpc_action :get_todo, :read, get_by: [:id]
```

```typescript
import { getTodo } from './ash_rpc';

const todo = await getTodo({
  fields: ["id", "title", "completed", "priority"],
  getBy: { id: "todo-123" }
});

if (todo.success) {
  console.log("Todo:", todo.data);
}
```

Or write a read action that returns one record itself (`get? true`) and takes the lookup values as arguments, which the generated function takes as `input`:

```elixir
# On the resource
read :get_by_id do
  get? true
  argument :id, :uuid, allow_nil?: false
  filter expr(id == ^arg(:id))
end
```

```elixir
# In the domain's typescript_rpc block
rpc_action :get_todo_by_id, :get_by_id
```

```typescript
import { getTodoById } from './ash_rpc';

const todo = await getTodoById({
  fields: ["id", "title", "completed", "priority"],
  input: { id: "todo-123" }
});
```

Pick `get_by` to look records up by fields of an existing read action without writing a new one. Pick a `get? true` read when the lookup needs logic of its own (arguments that aren't fields, extra filters or preparations), or when other code calls the same action. See [`get?`](../features/rpc-action-options.md#get) and [`get_by`](../features/rpc-action-options.md#get_by). Reads use `get_by`; update and destroy actions take the record's `identity` instead (configured with `identities`, see [Update Operations](#update-operations)).

The other examples in the guides use the `get_by` form, `getTodo({ getBy: { id } })`.

### Get by Specific Fields

Use `get_by` actions to lookup records by specific fields:

```elixir
# Elixir configuration
rpc_action :get_user_by_email, :read, get_by: [:email]
```

```typescript
const user = await getUserByEmail({
  getBy: { email: "user@example.com" },
  fields: ["id", "name", "email"]
});
```

### Handling Not Found

Use `not_found_error?: false` to return `null` instead of an error:

```elixir
# Elixir configuration
rpc_action :find_user, :read, get_by: [:email], not_found_error?: false
```

```typescript
const user = await findUser({
  getBy: { email: "maybe@example.com" },
  fields: ["id", "name"]
});

if (user.success) {
  if (user.data) {
    console.log("Found:", user.data.name);
  } else {
    console.log("User not found");
  }
}
```

### With Relationships

Include related data using nested field selection:

```typescript
const todo = await getTodo({
  fields: [
    "id",
    "title",
    { user: ["name", "email"] }
  ],
  getBy: { id: "todo-123" }
});

if (todo.success) {
  console.log("Todo:", todo.data.title);
  console.log("Created by:", todo.data.user?.name); // a belongs_to is nullable unless allow_nil? false
}
```

### Calculated Fields

Request calculated fields computed by your Ash resource:

```typescript
const todo = await getTodo({
  fields: [
    "id",
    "title",
    "dueDate",
    "isOverdue",      // Boolean calculation
    "daysUntilDue"    // Integer calculation
  ],
  getBy: { id: "todo-123" }
});
```

## Create Operations

```typescript
import { createTodo } from './ash_rpc';

const newTodo = await createTodo({
  fields: ["id", "title", "createdAt"],
  input: {
    title: "Learn AshTypescript",
    priority: "high",
    dueDate: "2024-01-01",
    userId: "user-id-123"
  }
});

if (newTodo.success) {
  console.log("Created todo:", newTodo.data);
} else {
  console.error("Failed to create:", newTodo.errors);
}
```

## Update Operations

Update existing records using a **separate identity parameter**:

```typescript
import { updateTodo } from './ash_rpc';

const updatedTodo = await updateTodo({
  fields: ["id", "title", "priority", "updatedAt"],
  identity: "todo-123",  // Identity as separate parameter
  input: {
    title: "Updated: Learn AshTypescript",
    priority: "urgent"
  }
});
```

**Important**: The `identity` parameter is separate from the `input` object. This ensures identity fields cannot be accidentally modified.

### Update with Named Identities

Configure update actions to use named identities instead of the primary key. `identities` takes identity names (or `:_primary_key`), so first define the identity on the resource:

```elixir
# On the resource
identities do
  identity :unique_email, [:email]
end
```

```elixir
# In the domain's typescript_rpc block
rpc_action :update_user_by_email, :update, identities: [:unique_email]
```

The `identity` parameter's keys are the identity's fields:

```typescript
const updated = await updateUserByEmail({
  identity: { email: "user@example.com" },
  input: { name: "New Name" },
  fields: ["id", "name"]
});
```

See [RPC Action Options](../features/rpc-action-options.md) for detailed identity configuration.

## Delete Operations

```typescript
import { destroyTodo } from './ash_rpc';

const deletedTodo = await destroyTodo({
  identity: "todo-123"
});

if (deletedTodo.success) {
  console.log("Todo deleted successfully");
}
```

### Delete with Named Identities

```elixir
# Elixir configuration (with the :unique_email identity above)
rpc_action :destroy_user_by_email, :destroy, identities: [:unique_email]
```

```typescript
await destroyUserByEmail({
  identity: { email: "user@example.com" }
});
```

## Error Handling

All RPC functions return a `{success: true/false}` structure:

```typescript
const result = await createTodo({
  fields: ["id", "title"],
  input: { title: "New Todo", userId: "user-id-123" },
  headers: buildCSRFHeaders()
});

if (result.success) {
  console.log("Created:", result.data);
} else {
  result.errors.forEach(error => {
    // message is a template (%{field}); interpolateMessage fills it in from error.vars
    console.error(`Error: ${interpolateMessage(error)}`);
    if (error.fields.length > 0) {
      console.error(`Fields: ${error.fields.join(', ')}`);
    }
  });
}
```

`interpolateMessage` is your own helper; see [Message Interpolation](error-handling.md#message-interpolation). See [Error Handling](error-handling.md) for comprehensive error handling strategies.

## Authentication and Headers

All RPC functions accept optional headers:

```typescript
import { listTodos, buildCSRFHeaders } from './ash_rpc';

// With CSRF protection
const csrfTodos = await listTodos({
  fields: ["id", "title"],
  headers: buildCSRFHeaders()
});

// With Bearer token
const bearerTodos = await listTodos({
  fields: ["id", "title"],
  headers: {
    "Authorization": "Bearer your-token-here"
  }
});

// Combined
const combinedTodos = await listTodos({
  fields: ["id", "title"],
  headers: {
    ...buildCSRFHeaders(),
    "Authorization": "Bearer your-token-here"
  }
});
```

## Complete Example

```typescript
import {
  listTodos,
  getTodo,
  createTodo,
  updateTodo,
  destroyTodo,
  buildCSRFHeaders
} from './ash_rpc';

async function crudExample() {
  const headers = buildCSRFHeaders();

  // 1. Create
  const createResult = await createTodo({
    fields: ["id", "title", "createdAt"],
    input: { title: "Learn AshTypescript CRUD", priority: "high", userId: "user-123" },
    headers
  });

  if (!createResult.success) return;

  const todoId = createResult.data.id;

  // 2. Read (single)
  const getResult = await getTodo({
    fields: ["id", "title", "priority", { user: ["name"] }],
    getBy: { id: todoId },
    headers
  });

  // 3. Read (list)
  const listResult = await listTodos({
    fields: ["id", "title", "completed"],
    filter: { completed: { eq: false } },
    headers
  });

  // 4. Update
  const updateResult = await updateTodo({
    fields: ["id", "title", "updatedAt"],
    identity: todoId,
    input: { title: "Mastered AshTypescript CRUD" },
    headers
  });

  // 5. Delete
  const deleteResult = await destroyTodo({
    identity: todoId,
    headers
  });
}
```

## Next Steps

- [Field Selection](field-selection.md) - Advanced field selection patterns
- [Querying Data](querying-data.md) - Pagination, sorting, and filtering
- [Error Handling](error-handling.md) - Comprehensive error handling
- [RPC Action Options](../features/rpc-action-options.md) - Identity lookups, load restrictions
- [Custom Fetch](../advanced/custom-fetch.md) - Request customization and interceptors
