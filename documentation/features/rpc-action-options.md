<!--
SPDX-FileCopyrightText: 2025 Torkild G. Kjevik
SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>

SPDX-License-Identifier: MIT
-->

# RPC Action Options

This guide covers all configuration options available for `rpc_action` declarations, including load restrictions, query controls, identity lookups, and more.

## Overview

Each `rpc_action` accepts two required arguments and optional configuration:

```elixir
rpc_action :function_name, :ash_action_name, options
```

| Argument | Description |
|----------|-------------|
| First | Name of the generated TypeScript function |
| Second | Name of the Ash action to execute |
| Options | Keyword list of configuration options |

The function name is the first argument under the `output_field_formatter`, so it
must be a TypeScript identifier and can't be a JavaScript reserved word, and the first
argument can't contain a `?` or an underscore before a digit. Compiling the manifest
fails otherwise: `rpc_action :delete, :destroy` gives "Invalid generated names found."
with the line `- function "delete", a JavaScript reserved word: rename the rpc_action,
for example :delete_item`. Use a name like `:delete_todo`. Names that only contain a
reserved word (`:import_users`) are fine.

## Load Restrictions

Control which relationships and calculations clients can request using `allowed_loads` and `denied_loads`.

Load restrictions shape the API surface of an action — they are **not** an authorization mechanism. Access control is handled by your Ash policies (including field policies), which apply to every load regardless of these options. Use load restrictions to keep an endpoint's loadable surface tight, most commonly to stop clients from requesting expensive loads (heavy aggregates, deep relationship trees) on actions that don't need them.

Both lists are checked when the manifest compiles: every entry must resolve to a loadable public field (relationship, calculation, aggregate, embedded-resource or union attribute), with nested keywords checked against the relationship's destination, the embedded resource, the resource a calculation returns, or a union's members. Calculations and aggregates that return no resource or union take no nested keywords. A typo is reported as a compile warning (an error under `mix compile --warnings-as-errors`), and `mix ash_typescript.codegen` fails with it, instead of the entry silently never matching.

The paths start at the resource the action's records are of. For a generic action that returns a resource (or an array of one), that is the returned resource, in the check, in the runtime and in the generated types. A generic action that returns no records (a scalar, a typed map) takes neither option.

### allowed_loads (Whitelist)

Only allow loading specific fields:

```elixir
typescript_rpc do
  resource MyApp.Todo do
    # Only user and tags can be loaded
    rpc_action :list_todos, :read, allowed_loads: [:user, :tags]
  end
end
```

```typescript
// Allowed
const result = await listTodos({
  fields: ["id", "title", { user: ["name"], tags: ["name"] }]
});

// Error: "comments" not in allowed_loads
const result = await listTodos({
  fields: ["id", "title", { comments: ["text"] }]
});
```

### denied_loads (Blacklist)

Block specific fields while allowing all others:

```elixir
typescript_rpc do
  resource MyApp.Todo do
    # Everything except the expensive aggregates can be loaded
    rpc_action :list_todos, :read, denied_loads: [:activity_stats, :full_history]
  end
end
```

```typescript
// Allowed (user is not denied)
const result = await listTodos({
  fields: ["id", "title", { user: ["name"] }]
});

// Error: "activityStats" is denied
const result = await listTodos({
  fields: ["id", "title", { activityStats: ["totalEvents"] }]
});
```

### Nested Load Restrictions

Restrict nested relationships using keyword list syntax:

```elixir
typescript_rpc do
  resource MyApp.Todo do
    # Allow user, but only allow loading user's public_profile
    rpc_action :list_todos, :read,
      allowed_loads: [
        :tags,
        user: [:public_profile]
      ]
  end
end
```

```typescript
// Allowed
const result = await listTodos({
  fields: [
    "id",
    { user: ["name", { publicProfile: ["bio"] }] }
  ]
});

// Error: user.privateSettings not allowed
const result = await listTodos({
  fields: [
    "id",
    { user: ["name", { privateSettings: ["data"] }] }
  ]
});
```

### Restrictions Through Union Members

Under a union (an attribute, calculation or aggregate of an `Ash.Type.Union` type, or an array of one), the next level names the union's members, the same way field selection does. A member holding a resource takes that resource's fields under it:

```elixir
typescript_rpc do
  resource MyApp.Todo do
    # `content` is a union with members `text` (an embedded resource),
    # `checklist` and `note` (a string)
    rpc_action :list_todos, :read,
      denied_loads: [content: [text: [:display_text]]]
  end
end
```

```typescript
// Allowed: other fields of the member, and other members
const result = await listTodos({
  fields: ["id", { content: [{ text: ["text"] }, { checklist: ["title"] }, "note"] }]
});

// Type error, and load_denied at runtime
const denied = await listTodos({
  fields: ["id", { content: [{ text: ["displayText"] }] }]
});
```

A member's own fields go under the member, never directly under the union: `content: [:display_text]` is rejected (there is no member `display_text`), and so is an entry under a scalar member (`content: [note: [:x]]`).

### Attributes Are Never Restricted

Load restrictions restrict loads (relationships, calculations, aggregates), never attributes, and the generated types follow the runtime:

- A bare embedded or union attribute in `denied_loads` (`denied_loads: [:metadata]`), or a bare member (`content: [:text]`), denies the loads under it only: its attributes stay selectable, so the types give it its attributes only (scalar members are unchanged). A bare relationship, calculation or aggregate is a load, and is removed.
- Under `allowed_loads`, an embedded or union attribute you don't name keeps its attributes only (each resource member of a union too): `allowed_loads: [:user]` still lets clients select `metadata: ["category"]`, but not a calculation under it. A flat allowed relationship (`allowed_loads: [:user]`) is typed with its attributes only the same way, down through its union and embedded attributes.
- A restricted `has_many` / `many_to_many` keeps its nested query options (`page`, `filter`, `sort`), as on an unrestricted action.

### TypeScript Type Generation

Load restrictions affect the generated TypeScript types. With `allowed_loads`, only the allowed fields appear in the field selection types:

```elixir
rpc_action :list_todos, :read, allowed_loads: [:user]
```

```typescript
// Generated type only includes "user" as a loadable field
// "comments", "tags", etc. are not available in autocomplete
const result = await listTodos({
  fields: ["id", "title", { user: ["name"] }]  // Only user is available
});
```

### Error Responses

When a client requests a restricted field:

```typescript
// With allowed_loads: [:user]
const result = await listTodos({
  fields: ["id", { comments: ["text"] }]  // "comments" not allowed
});

// Returns:
// {
//   success: false,
//   errors: [{
//     type: "load_not_allowed",
//     message: "Loading the following fields is not allowed: %{fields}",
//     vars: { fields: "comments" },
//     fields: ["comments"]
//   }]
// }
```

```typescript
// With denied_loads: [:activity_stats]
const result = await listTodos({
  fields: ["id", { activityStats: ["totalEvents"] }]
});

// Returns:
// {
//   success: false,
//   errors: [{
//     type: "load_denied",
//     message: "Loading the following fields is denied: %{fields}",
//     vars: { fields: "activityStats" },
//     fields: ["activityStats"]
//   }]
// }
```

### When to Use Each

| Option | Use When |
|--------|----------|
| `allowed_loads` | An action only needs a small, known set of loadable fields |
| `denied_loads` | Most fields are fine and you only need to block a few expensive ones |

**Best practice**: Use `allowed_loads` when you want a lean endpoint with an explicit loadable surface. Use `denied_loads` when you only need to keep a few expensive loads off an action. In both cases, rely on Ash policies — not load restrictions — for access control.

## Query Controls

### enable_filter?

Disable client-side filtering:

```elixir
typescript_rpc do
  resource MyApp.Todo do
    # Standard action with filtering
    rpc_action :list_todos, :read

    # Server controls filtering via action arguments
    rpc_action :list_recent_todos, :list_recent, enable_filter?: false
  end
end
```

When `enable_filter?: false`:
- Passing `filter` is a TypeScript error (the config types it as `never`)
- The resource's `FilterInput` type is still generated for other actions
- A `filter` sent by the client is rejected with a `filter_not_supported` error (`details.reason: "disabled"`)
- The same applies to nested relationship load options of the action (`{ comments: { filter, fields } }`): their `filter` is omitted from the types too, and rejected with the same error

```typescript
// With enable_filter?: false
const result = await listRecentTodos({
  fields: ["id", "title"],
  input: { daysBack: 7 }  // Use action arguments for filtering
  // filter: { ... }      // Type error
});
```

### enable_sort?

Disable client-side sorting:

```elixir
typescript_rpc do
  resource MyApp.Todo do
    # Standard action with sorting
    rpc_action :list_todos, :read

    # Server controls ordering
    rpc_action :list_ranked_todos, :read, enable_sort?: false
  end
end
```

When `enable_sort?: false`:
- Passing `sort` is a TypeScript error (the config types it as `never`)
- A `sort` sent by the client is rejected with a `sort_not_supported` error (`details.reason: "disabled"`)
- The same applies to nested relationship load options of the action (`{ comments: { sort, fields } }`): their `sort` is omitted from the types too, and rejected with the same error

```typescript
// With enable_sort?: false
const result = await listRankedTodos({
  fields: ["id", "title", "rank"]
  // sort: "-rank"  // Type error
});
```

### Combining Controls

```elixir
# Fully server-controlled action
rpc_action :list_curated_todos, :read,
  enable_filter?: false,
  enable_sort?: false,
  allowed_loads: [:user]
```

## Get Actions

### get?

Constrain a read action to return a single record:

```elixir
typescript_rpc do
  resource MyApp.User do
    rpc_action :get_current_user, :current_user, get?: true
  end
end
```

Uses `Ash.read_one` instead of `Ash.read`, returning a single record or error,
so use it on a read action that yields at most one record (here, one that
filters to the actor). To look up a record by its fields, use `get_by`.

### get_by

Look up a single record by specific fields:

```elixir
typescript_rpc do
  resource MyApp.User do
    rpc_action :get_user_by_email, :read, get_by: [:email]
  end
end
```

```typescript
const result = await getUserByEmail({
  getBy: { email: "user@example.com" },
  fields: ["id", "name", "email"]
});
```

### not_found_error?

Control behavior when a get action finds no record:

```elixir
typescript_rpc do
  resource MyApp.User do
    # Returns error when not found (default)
    rpc_action :get_user, :read, get_by: [:id]

    # Returns null when not found
    rpc_action :find_user, :read, get_by: [:email], not_found_error?: false
  end
end
```

```typescript
// With not_found_error?: false
const result = await findUser({
  getBy: { email: "maybe@example.com" },
  fields: ["id", "name"]
});

if (result.success) {
  if (result.data) {
    console.log("Found:", result.data.name);
  } else {
    console.log("User not found");  // No error, just null
  }
}
```

## Identity Lookups

Control how records are located for update and destroy actions.

### Primary Key (Default)

```elixir
rpc_action :update_user, :update
# Equivalent to: identities: [:_primary_key]
```

```typescript
await updateUser({
  identity: "550e8400-e29b-41d4-a716-446655440000",
  input: { name: "New Name" },
  fields: ["id", "name"]
});
```

### Named Identity

First define the identity on your resource:

```elixir
defmodule MyApp.User do
  use Ash.Resource

  identities do
    identity :unique_email, [:email]
  end
end
```

Then configure the RPC action:

```elixir
rpc_action :update_user_by_email, :update, identities: [:unique_email]
```

```typescript
await updateUserByEmail({
  identity: { email: "user@example.com" },
  input: { name: "New Name" },
  fields: ["id", "name"]
});
```

### Multiple Identities

Allow either primary key or named identity:

```elixir
rpc_action :update_user, :update, identities: [:_primary_key, :unique_email]
```

```typescript
// By primary key
await updateUser({
  identity: "550e8400-e29b-41d4-a716-446655440000",
  input: { name: "Via PK" },
  fields: ["id"]
});

// By email
await updateUser({
  identity: { email: "user@example.com" },
  input: { name: "Via Email" },
  fields: ["id"]
});
```

### Actor-Scoped Actions

For actions that operate on the current actor:

```elixir
# The action's filter scopes it to the actor's own record
defmodule MyApp.User do
  actions do
    update :update_me do
      accept [:name]
      filter expr(id == ^actor(:id))
    end
  end
end

# No identity needed
rpc_action :update_me, :update_me, identities: []
```

```typescript
// No identity parameter - operates on authenticated user
await updateMe({
  input: { name: "My New Name" },
  fields: ["id", "name"]
});
```

### Composite Identities

Identities spanning multiple fields:

```elixir
identities do
  identity :by_tenant_user, [:tenant_id, :user_id]
end

rpc_action :update_subscription, :update, identities: [:by_tenant_user]
```

```typescript
await updateSubscription({
  identity: {
    tenantId: "tenant-uuid",
    userId: "user-uuid"
  },
  input: { status: "active" },
  fields: ["id", "status"]
});
```

## Metadata Fields

Expose action metadata to clients:

```elixir
rpc_action :list_todos, :read, show_metadata: [:total_count, :has_more]
```

See [Action Metadata](action-metadata.md) for details.

## Quick Reference

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `allowed_loads` | `list(atom \| keyword)` | `nil` | Whitelist of loadable fields |
| `denied_loads` | `list(atom \| keyword)` | `nil` | Blacklist of loadable fields |
| `enable_filter?` | `boolean` | `true` | Enable client-side filtering |
| `enable_sort?` | `boolean` | `true` | Enable client-side sorting |
| `get?` | `boolean` | `false` | Return single record |
| `get_by` | `list(atom)` | `[]` | Fields for single-record lookup |
| `not_found_error?` | `boolean \| nil` | `nil` (global `not_found_error?`, default `true`) | Error vs null on not found |
| `identities` | `list(atom)` | `[:_primary_key]` | Allowed identity lookups |
| `read_action` | `atom` | `nil` | Read action used to find records for update and destroy; must be an existing `public?` read action, and only update and destroy rpc_actions take it (checked when the manifest compiles) |
| `show_metadata` | `list(atom) \| boolean \| nil` | `nil` | Metadata fields to expose: `nil` or `true` all, `false` or `[]` none, a list those fields |
| `metadata_field_names` | `list({atom, string})` | `[]` | Metadata field name mappings |
| `namespace` | `string` | `nil` | Organize action into namespace |
| `description` | `string` | `nil` | Custom JSDoc description |
| `deprecated` | `boolean \| string` | `nil` | Mark as deprecated |
| `see` | `list(atom)` | `[]` | Related actions for @see tags |

## Next Steps

- [Querying Data](../guides/querying-data.md) - Filtering, sorting, pagination
- [CRUD Operations](../guides/crud-operations.md) - Update and destroy patterns
- [Action Metadata](action-metadata.md) - Exposing metadata to clients
- [Field Selection](../guides/field-selection.md) - Field selection patterns
- [Developer Experience](developer-experience.md) - Namespaces, JSDoc, and manifest generation
