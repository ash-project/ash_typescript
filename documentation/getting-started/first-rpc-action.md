<!--
SPDX-FileCopyrightText: 2025 Torkild G. Kjevik
SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>

SPDX-License-Identifier: MIT
-->

# Your First RPC Action

This guide walks you through making your first type-safe API call with AshTypescript. By the end, you'll understand the core concepts that make AshTypescript powerful.

## Prerequisites

Complete the [Installation](installation.md) guide first.

## Understanding the Generated Code

After running `mix ash.codegen`, you'll have two TypeScript files next to each other:

- `assets/js/ash_rpc.ts` (your `output_file`): the **RPC functions** for each exposed action and **helper utilities** like `buildCSRFHeaders()`
- `assets/js/ash_types.ts`: the **type definitions** for your Ash resources and the **field selection types** for type-safe queries

`ash_rpc.ts` re-exports the types from `ash_types.ts` (`export type *`), so you can import the types from `./ash_rpc`. The values `ash_types.ts` exports, such as the `<resource>FilterFields` and `<resource>SortFields` arrays, aren't re-exported: import those from `./ash_types`.

## Making Your First Call

The installer adds the RPC routes to your router's `scope "/"`, which in a generated Phoenix app pipes through `:browser`. That pipeline checks a CSRF token on every POST, so calls from the browser pass it with `buildCSRFHeaders()`. Without it the server answers 403 and the call returns a `network_error`.

### List Records

```typescript
import { listTodos, buildCSRFHeaders } from './ash_rpc';

async function fetchTodos() {
  const result = await listTodos({
    fields: ["id", "title", "completed"],
    headers: buildCSRFHeaders()
  });

  if (result.success) {
    console.log("Todos:", result.data);
  } else {
    console.error("Error:", result.errors);
  }
}
```

**Key concept: Field Selection**

The `fields` parameter specifies exactly which fields you want returned. This provides:
- **Reduced payload size** - only requested data is sent
- **Better performance** - Ash only loads what you need
- **Full type safety** - TypeScript knows the exact shape of your response

### Create a Record

```typescript
import { createTodo, buildCSRFHeaders } from './ash_rpc';

async function addTodo(title: string) {
  const result = await createTodo({
    fields: ["id", "title", "completed"],
    input: {
      title: title
    },
    headers: buildCSRFHeaders()
  });

  if (result.success) {
    console.log("Created:", result.data);
    return result.data;
  } else {
    console.error("Failed:", result.errors);
    return null;
  }
}
```

### Get a Single Record

The `get_todo` action was declared with `get_by: [:id]`, so the generated function takes a `getBy` parameter:

```typescript
import { getTodo, buildCSRFHeaders } from './ash_rpc';

async function fetchTodo(id: string) {
  const result = await getTodo({
    fields: ["id", "title", "completed"],
    getBy: { id },
    headers: buildCSRFHeaders()
  });

  if (result.success) {
    console.log("Todo:", result.data);
  }
}
```

## Including Relationships

One of AshTypescript's powerful features is nested field selection for relationships. Assuming your resource also defines `user` and `tags` relationships (to resources that are themselves exposed via RPC):

```typescript
const result = await getTodo({
  fields: [
    "id",
    "title",
    {
      user: ["name", "email"],
      tags: ["name", "color"]
    }
  ],
  getBy: { id: "123" },
  headers: buildCSRFHeaders()
});

if (result.success) {
  console.log("Todo:", result.data.title);
  console.log("Created by:", result.data.user?.name); // a belongs_to is nullable unless allow_nil? false
  console.log("Tags:", result.data.tags.map(t => t.name).join(", "));
}
```

TypeScript automatically infers the correct types for nested relationships.

## Handling Errors

All RPC functions return a discriminated union with `success: true` or `success: false`:

```typescript
const result = await createTodo({
  fields: ["id", "title"],
  input: { title: "New Todo" },
  headers: buildCSRFHeaders()
});

if (result.success) {
  // TypeScript knows result.data exists here
  const todo = result.data;
  console.log("Created:", todo.id);
} else {
  // TypeScript knows result.errors exists here
  result.errors.forEach(error => {
    // message is a template (%{field}); fill it in from error.vars
    console.error(interpolateMessage(error));

    // Field-specific errors include the field name
    if (error.fields.length > 0) {
      console.error(`  Fields: ${error.fields.join(', ')}`);
    }
  });
}
```

`interpolateMessage` is a small helper of your own; [Message Interpolation](../guides/error-handling.md#message-interpolation) shows one.

## CSRF and Authentication Headers

Every RPC function takes a `headers` option. Routes behind the `:browser` pipeline need the CSRF token on every call, whether or not the user is signed in; other headers, such as a Bearer token, go next to it:

```typescript
import { listTodos, buildCSRFHeaders } from './ash_rpc';

// With CSRF protection (for browser-based apps)
const csrfResult = await listTodos({
  fields: ["id", "title"],
  headers: buildCSRFHeaders()
});

// With Bearer token authentication (routes in a pipeline without CSRF protection, such as :api)
const bearerResult = await listTodos({
  fields: ["id", "title"],
  headers: {
    "Authorization": "Bearer your-token-here"
  }
});

// Combining both (routes behind :browser)
const combinedResult = await listTodos({
  fields: ["id", "title"],
  headers: {
    ...buildCSRFHeaders(),
    "Authorization": "Bearer your-token-here"
  }
});
```

## Complete Example

Here's a complete example showing all CRUD operations:

```typescript
import {
  listTodos,
  getTodo,
  createTodo,
  updateTodo,
  destroyTodo,
  buildCSRFHeaders
} from './ash_rpc';

async function crudDemo() {
  const headers = buildCSRFHeaders();

  // CREATE
  const createResult = await createTodo({
    fields: ["id", "title"],
    input: { title: "Learn AshTypescript" },
    headers
  });

  if (!createResult.success) {
    console.error("Create failed:", createResult.errors);
    return;
  }

  const todoId = createResult.data.id;

  // READ (single)
  const getResult = await getTodo({
    fields: ["id", "title", "completed"],
    getBy: { id: todoId },
    headers
  });

  // READ (list)
  const listResult = await listTodos({
    fields: ["id", "title", "completed"],
    headers
  });

  // UPDATE
  const updateResult = await updateTodo({
    fields: ["id", "title", "completed"],
    identity: todoId,
    input: { title: "Mastered AshTypescript" },
    headers
  });

  // DELETE
  const deleteResult = await destroyTodo({
    identity: todoId,
    headers
  });
}
```

## What's Next?

Now that you understand the basics, explore:

- [CRUD Operations](../guides/crud-operations.md) - Complete guide to all CRUD patterns
- [Field Selection](../guides/field-selection.md) - Advanced field selection techniques
- [Querying Data](../guides/querying-data.md) - Filtering, sorting, and pagination
- [Error Handling](../guides/error-handling.md) - Comprehensive error handling strategies
- [Frontend Frameworks](frontend-frameworks.md) - React, Vue, and other integrations
