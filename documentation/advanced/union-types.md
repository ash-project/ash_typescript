<!--
SPDX-FileCopyrightText: 2025 Torkild G. Kjevik
SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>

SPDX-License-Identifier: MIT
-->

# Union Types

AshTypescript provides comprehensive support for Ash union types with selective field access. Union types allow a single field to hold values of different types, and AshTypescript lets you selectively request fields from specific union members.

For information on defining union types in your Ash resources, see the [Ash union type documentation](https://hexdocs.pm/ash/Ash.Type.Union.html).

## Selective Field Access

Use the unified field selection syntax to request fields from specific union members:

```typescript
// TypeScript usage with union field selection
const todo = await getTodo({
  fields: [
    "id", "title",
    { content: ["note", { checklist: ["title", "completedCount"] }] }
  ],
  getBy: { id: "todo-123" }
});
```

In this example:
- `"note"` requests the `note` union member (a simple string primitive)
- `{ checklist: ["title", "completedCount"] }` requests specific fields from the `checklist` union member (an embedded resource)

The result holds only the record's active member, under its client name (`{ checklist: { title: "...", completedCount: 2 } }`). When the active member wasn't selected, the whole value is `null`. Selecting the union bare (`"content"`) fails with `requires_field_selection`, and naming something that isn't a member fails with `unknown_union_field`.

## Type Safety

The result type is inferred from the selection, with one key per selected member. At runtime only the active member's key is present, but the type says so only for primitive members, typed `T | undefined`. Embedded resource and resource members are typed as present, and typed map members as `T | null`. For the selection above, `content` is typed like this (an illustration, not a generated type):

```typescript
type SelectedContent = {
  note: string | undefined;
  checklist: { title: string; completedCount: number | null };
} | null;
```

So TypeScript accepts `todo.content.checklist.title` when `note` is the active member, and it throws at runtime. Check which member is active before reading one, rather than relying on the type: compare a primitive member with `undefined`, or check for a member's key or value.

```typescript
if (todo.content?.note !== undefined) {
  console.log(todo.content.note); // the note member is active
} else if (todo.content?.checklist) {
  // A runtime check: the type doesn't narrow, checklist is always typed present
  console.log(todo.content.checklist.title);
}

// Or check for the member's key, which only the active member has
if (todo.content && "checklist" in todo.content) {
  const title: string = todo.content.checklist.title;
}
```

## Nested Union Members

Union members can be embedded resources with their own fields:

```elixir
attribute :content, :union do
  constraints types: [
    note: [type: :string],                       # Primitive member
    checklist: [type: MyApp.ChecklistContent],   # Embedded resource
    attachment: [type: MyApp.AttachmentContent]  # Embedded resource
  ]
end
```

```typescript
// Request specific fields from different union members
const todo = await getTodo({
  fields: [
    "id",
    {
      content: [
        "note",  // Primitive member - just include the name
        {
          checklist: ["title", "completedCount"],  // Embedded: select fields
          attachment: ["url", "mimeType", "size"]  // Embedded: select fields
        }
      ]
    }
  ],
  getBy: { id: "todo-123" }
});
```

## Union Input

A union value sent as input (an action argument or accepted attribute) is wrapped in an object with exactly one key, the member's client name. The generated input types have this shape:

```typescript
// Generated input type for the `content` attribute
content?: { note: string } | { checklist: TodoContentChecklistInputSchema } | ... | null | undefined;
```

```typescript
await createTodo({
  input: { title: "Groceries", content: { note: "Milk and eggs" } },
  fields: ["id"]
});

await createTodo({
  input: {
    title: "Groceries",
    content: { checklist: { title: "Shopping", items: [] } }
  },
  fields: ["id"]
});
```

An input that isn't an object, names no member, or names more than one member fails with `invalid_union_input`. Its `path` holds the input keys and array indexes down to the union value (`["content"]` for a top-level `content` input, `["items", 2, "content"]` inside the third item of a list), and each bad union input in a request gets its own error, next to any `unknown_input` errors. For an input that names no member or several, `details.suggestion` (sent with [`show_error_details?/0`](../guides/error-handling.md#showing-error-details-in-development) on) is a template whose `%{expectedMembers}` placeholder `vars.expectedMembers` fills with the member names; for one that isn't an object, it shows the `{"member_name": value}` shape.

## Next Steps

- [Embedded Resources](embedded-resources.md) - Understand embedded resource handling
- [Field Selection](../guides/field-selection.md) - Master field selection syntax
- [Ash Union Types](https://hexdocs.pm/ash/Ash.Type.Union.html) - Learn about defining union types in Ash
