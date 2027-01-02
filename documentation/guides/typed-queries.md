<!--
SPDX-FileCopyrightText: 2025 Torkild G. Kjevik
SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>

SPDX-License-Identifier: MIT
-->

# Typed Queries

Typed queries provide type-safe access to server-fetched data in full-stack Phoenix applications. When your Phoenix controller fetches data and passes it to the frontend as page props, typed queries ensure proper TypeScript types for that data.

## When to Use Typed Queries

Typed queries are designed for **full-stack web applications** where your Phoenix backend serves your frontend directly. We recommend using [Inertia.js](https://inertiajs.com/) with React or Svelte for this architecture—it provides seamless SSR, type-safe page props, and excellent developer experience.

## The Problem: Passing Ash Data to Inertia

When using Inertia.js, Phoenix controllers pass data as props to your React/Svelte pages. Without typed queries, you face two problems:

### Problem 1: JSON Encoding Errors

Ash resource structs contain internal metadata that cannot be serialized:

```elixir
# This will FAIL with Jason encoding errors
def index(conn, _params) do
  todos = Ash.read!(MyApp.Todo)

  conn
  |> assign_prop(:todos, todos)  # Protocol.UndefinedError!
  |> render_inertia("TodoList")
end
```

The error: `protocol Jason.Encoder not implemented for MyApp.Todo (a struct)`

### Problem 2: No Type Safety

Even if you manually convert to maps, your frontend has no type information:

```svelte
<script lang="ts">
  interface Props {
    todos: any[];  // No type safety
  }

  let { todos }: Props = $props();
</script>
```

## How Typed Queries Solve This

Typed queries define the field selection once in Elixir, then generate:

1. **Plain maps** - Safe for JSON serialization
2. **A TypeScript result type** - The exact shape of data returned
3. **A fields constant** - For client-side re-fetching if needed

```elixir
# Define once in your domain
typed_query :dashboard_todo, :read do
  ts_result_type_name "DashboardTodo"
  ts_fields_const_name "dashboardTodoFields"

  fields [:id, :title, :priority, %{user: [:name]}]
end
```

```typescript
// Generated TypeScript: a list read's result type is the array of records
// (a get-style action gives the record type)
export type DashboardTodo = Array<InferResult<TodoResourceSchema, ["id", "title", "priority", { user: ["name"] }]>>;

// (checked against the resource's own field selection, with filters and sorts
// allowed, not against an rpc_action's Fields type, which may restrict loads)
export const dashboardTodoFields = [
  "id", "title", "priority", { user: ["name"] }
] satisfies UnifiedFieldSelection<TodoResourceSchema>[];
```

## Complete Inertia Example

### Step 1: Define the Typed Query

```elixir
defmodule MyApp.Domain do
  use Ash.Domain, extensions: [AshTypescript.Rpc]

  typescript_rpc do
    resource MyApp.Todo do
      rpc_action :list_todos, :read

      # Typed query for dashboard view
      typed_query :dashboard_todo, :read do
        ts_result_type_name "DashboardTodo"
        ts_fields_const_name "dashboardTodoFields"

        fields [
          :id,
          :title,
          :priority,
          :status,
          :completed,
          %{
            user: [:name, :avatar_url],
            tags: [:name, :color]
          }
        ]
      end

      # Typed query for list view (minimal fields for performance)
      typed_query :todo_list_item, :read do
        ts_result_type_name "TodoListItem"
        ts_fields_const_name "todoListItemFields"

        fields [:id, :title, :completed, :priority]
      end
    end
  end
end
```

### Step 2: Use in Your Phoenix Controller

```elixir
defmodule MyAppWeb.TodoController do
  use MyAppWeb, :controller

  def index(conn, _params) do
    # Use typed query - returns plain maps safe for JSON
    todos =
      case AshTypescript.run_typed_query(
             :dashboard_todo,      # Typed query name
             %{},                  # Params: :input, :page, :filter, :sort (required, may be empty)
             conn                  # Connection (for actor/tenant/authorization)
           ) do
        %{"success" => true, "data" => data} -> data
        _ -> []
      end

    conn
    |> assign_prop(:todos, todos)  # ✅ Safe - plain maps
    |> render_inertia("TodoList")
  end
end
```

**Important pattern matching:**
- Response is a **map with string keys**, not a tuple
- Pattern match on `%{"success" => true, "data" => data}`
- NOT `{:ok, data}` (common mistake!)

`AshTypescript.run_typed_query/4` (`name, params, conn, opts \\ []`) takes:

- `name`: the typed query's name, as an atom.
- `params`: a map with any of `:input`, `:page`, `:filter` and `:sort`. It is
  required; pass `%{}` when there are none. The query's `fields` are always
  the configured ones.
- `conn`: a `Plug.Conn`, a `Phoenix.Socket` or an `AshRpc.Context`, the source
  of the actor, tenant and context.
- `opts`: `profile:` runs it with another `AshRpc.Profile` than the manifest
  module's `rpc_profile:` (see
  [Your own profile](../reference/configuration.md#your-own-profile)), and
  `manifest:` runs against the given manifest instead of the profile's.

Typed queries only run server-side. A typed query isn't an RPC action, so a
client request can't name it. A name that isn't a typed query returns a
failure response with a `typed_query_not_found` error.

### Step 3: Use Generated Types in Your Page

**Svelte example:**

```svelte
<script lang="ts">
  import type { DashboardTodo } from '$js/ash_rpc';

  interface Props {
    todos: DashboardTodo;  // ✅ Type-safe!
  }

  let { todos }: Props = $props();
</script>

<ul>
  {#each todos as todo (todo.id)}
    <li>
      {todo.title}              <!-- ✅ Autocomplete works -->
      {todo.user?.name}         <!-- ✅ Type-safe nested access (a belongs_to is nullable unless allow_nil? false) -->
      {todo.priority}           <!-- ✅ TypeScript knows it's "low" | "medium" | "high" | null -->
    </li>
  {/each}
</ul>
```

**React example:**

```tsx
import type { DashboardTodo } from '../ash_rpc';

interface Props {
  todos: DashboardTodo;
}

export default function TodoList({ todos }: Props) {
  return (
    <ul>
      {todos.map(todo => (
        <li key={todo.id}>
          {todo.title}           {/* ✅ Autocomplete works */}
          {todo.user?.name}      {/* ✅ Type-safe nested access (a belongs_to is nullable unless allow_nil? false) */}
          {todo.priority}        {/* ✅ TypeScript knows it's "low" | "medium" | "high" | null */}
        </li>
      ))}
    </ul>
  );
}
```

## Client-Side Re-fetching

The generated fields constant allows client-side re-fetching with the same shape:

```svelte
<script lang="ts">
  import { listTodos, dashboardTodoFields, type DashboardTodo } from '$js/ash_rpc';

  interface Props {
    todos: DashboardTodo;
  }

  let { todos: initialTodos }: Props = $props();
  let todos = $state(initialTodos);
  let loading = $state(false);

  async function refresh() {
    loading = true;
    const result = await listTodos({ fields: dashboardTodoFields });
    if (result.success) {
      todos = result.data;  // Same type as initial props
    }
    loading = false;
  }
</script>

<button onclick={refresh} disabled={loading}>
  {loading ? 'Refreshing...' : 'Refresh'}
</button>

<ul>
  {#each todos as todo (todo.id)}
    <li>{todo.title}</li>
  {/each}
</ul>
```

## Selecting Fields

`fields` takes every selection an RPC call's `fields` takes, and is checked
against the resource when the manifest compiles. A has_many or many_to_many
relationship can take the same query options as in TypeScript (see
[Relationship Query Options](field-selection.md#relationship-query-options)),
in keyword or map form:

```elixir
typed_query :todos_with_recent_comments, :read do
  fields [
    :id,
    comments: %{
      filter: %{author_name: %{in: ["Ann", "Bob"]}},
      sort: [:inserted_at],
      limit: 3,
      fields: [:id, :content]
    }
  ]
end
```

The fields constant writes the options in the client's form, so the result type
infers them (a `page` option makes the relationship a page, as in an RPC call):

```typescript
export const todosWithRecentComments = ["id", { comments: { filter: { authorName: { in: ["Ann", "Bob"] } }, sort: ["insertedAt"], limit: 3, fields: ["id", "content"] } }] satisfies UnifiedFieldSelection<TodoResourceSchema>[];
```

Atoms are the Elixir names. Strings are client names, as a client sends them
(`"isActive"`, `"authorName"`, `%{"comments" => %{"limit" => 3, "fields" => ["id"]}}`
under `:camel_case`), so they only hold under the `output_field_formatter`
they were written for; a sort direction (`"-insertedAt"`) is only available as
a string. Structured filter values are written as the runtime takes them (a
union value wrapped in its member, `%{content: %{eq: %{priority_value: 8}}}`; a
typed map, keyword or tuple as a map of its fields) and rendered in the input
shape the generated filter types take, with client names. Filters and sorts are
checked when the manifest compiles as the runtime checks them: an unknown field,
a value an operator can't take or a sort that isn't a list of names is reported
with a line naming the relationship ("Invalid filter for relationship
'comments' at path []: No such field bogus for resource MyApp.Comment"), as a
warning when the manifest compiles (an error under
`mix compile --warnings-as-errors`), and `mix ash_typescript.codegen` fails with
it. That includes a value the field's type can't cast (a tuple or list for a string
field: "Invalid filter value at [:filter, :author_name, :eq]:
{:invalid_filter_value, \"A value of the field's type\"}") and a filter that is
a boolean ("Invalid filter value at [:filter]: :invalid_filter_statement").
A filter written as a list is the `and` of its statements, as the runtime reads
it (`filter: [title: [eq: "x"], completed: false]` becomes
`{ and: [{ title: { eq: "x" } }, { completed: { eq: false } }] }`), operators may
be a keyword list, and a tuple field's value may be an Elixir tuple of its
elements (`coordinates: %{eq: {1.5, 2.5}}` becomes
`{ latitude: 1.5, longitude: 2.5 }`), and a calculation's arguments go under
`input`, keyed by internal or client names
(`filtered_data: %{eq: "x", input: %{user_id: nil}}` becomes
`filteredData: { eq: "x", input: { userId: null } }`). A keyword field's value
given as a keyword list (`options: %{eq: [priority: 1]}`; write it as a map) has
no form in the generated filter types, and codegen raises.

## Passing Arguments

Use **atom keys** for arguments (you're in Elixir), wrapped in `:input`. Atom
keys are the Elixir names (`:user_id`); string keys are matched as the client
names the generated TypeScript uses (`"userId"` under `:camel_case`).

Typed queries take no `get_by` or `get?` option. To fetch one record, base the
query on a read action with `get? true` that takes the lookup values as
arguments: its result type is then the record instead of an array, and a miss
is a `not_found` error (under the global `not_found_error?`, `true` by default).

```elixir
# On the resource
read :get_by_id do
  get? true
  argument :id, :uuid, allow_nil?: false
  filter expr(id == ^arg(:id))
end

# In the resource's block in the domain's typescript_rpc
typed_query :todo_detail, :get_by_id do
  ts_result_type_name "TodoDetail"
  fields [:id, :title, :description, %{user: [:name]}]
end
```

```elixir
def show(conn, %{"id" => id}) do
  case AshTypescript.run_typed_query(
         :todo_detail,
         %{input: %{id: id}},  # ✅ Atom keys, wrapped in :input
         conn
       ) do
    %{"success" => true, "data" => todo} ->
      conn
      |> assign_prop(:todo, todo)
      |> render_inertia("TodoDetail")

    %{"success" => false} ->
      conn
      |> put_flash(:error, "Todo not found")
      |> redirect(to: "/todos")
  end
end
```

## Pagination

Use maps (not keyword lists) for pagination. With `:page`, `data` is a page map
(`results`, `hasMore`, …) rather than a list. The generated result type follows
the read's pagination:

- **Required pagination** (`required?: true`): `data` is always a page, and the
  result type is the page (offset, keyset, or either when the read supports
  both; its `type` field tells them apart).
- **Optional pagination**: the result type stays the plain array of records,
  which is what you get without `:page`. The page type is exported next to it
  as `<Name>PageResult`, the result type name without a trailing `Result`
  (`TodoListResult` → `TodoListPageResult`); use it for the `data` of a call
  with `:page`.

```elixir
def index(conn, params) do
  page_opts = %{limit: 50}
  page_opts = if params["after"], do: Map.put(page_opts, :after, params["after"]), else: page_opts

  todos =
    case AshTypescript.run_typed_query(
           :todo_list,
           %{page: page_opts},
           conn
         ) do
      %{"success" => true, "data" => data} -> data
      _ -> []
    end

  # ...
end
```

## Configuration Options

| Option | Required | Description |
|--------|----------|-------------|
| `ts_result_type_name` | No | Name for the generated TypeScript result type (default: the query name in PascalCase plus `Result`). It can't be a JavaScript reserved word or a predefined TypeScript type name (`string`, `any`, …) |
| `ts_fields_const_name` | No | Name for the generated fields constant (default: the formatted query name). The constant's name can't be a JavaScript reserved word (`delete`, `new`, …), so a query named `:delete` needs another name or a `ts_fields_const_name` |
| `fields` | Yes | Pre-configured field selection array |
| `description` | No | JSDoc description for the generated result type and fields constant |

## Best Practices

### 1. Name Types by View/Purpose

Name your typed queries after where they're used:

```elixir
# Good - describes the view/purpose
typed_query :dashboard_todo, :read do ...
typed_query :todo_list_item, :read do ...
typed_query :admin_todo_detail, :read do ...

# Avoid - describes content
typed_query :todo_with_user, :read do ...
typed_query :todo_full, :read do ...
```

### 2. Minimize Queries Per Page

When possible, design typed queries to fetch all needed data in a single call rather than making multiple queries:

```elixir
# Good - single query with nested data
typed_query :todo_detail, :get_by_id do
  fields [
    :id, :title, :description, :completed,
    %{user: [:name, :email], comments: [:id, :text, %{author: [:name]}]}
  ]
end

# Avoid - multiple separate queries for the same page
# typed_query :todo_basic, :read do ...
# typed_query :todo_user, :read do ...
# typed_query :todo_comments, :read do ...
```

### 3. Never Create Custom Interfaces

Always use the generated types—never duplicate:

```svelte
<!-- WRONG - Custom interface that can drift -->
<script lang="ts">
  interface Todo {
    id: string;
    title: string;
    user: { name: string };
  }

  interface Props {
    todos: Todo[];
  }
</script>

<!-- CORRECT - Use generated type -->
<script lang="ts">
  import type { DashboardTodo } from '$js/ash_rpc';

  interface Props {
    todos: DashboardTodo;
  }
</script>
```

### 4. Match Server and Client Queries

If you support client-side re-fetching, use the same fields constant:

```svelte
<script lang="ts">
  import { listTodos, dashboardTodoFields, type DashboardTodo } from '$js/ash_rpc';

  // Initial data from server (uses same typed query)
  interface Props {
    todos: DashboardTodo;
  }

  let { todos: initialTodos }: Props = $props();
  let todos = $state(initialTodos);

  // Re-fetch uses same fields
  async function refresh() {
    const result = await listTodos({ fields: dashboardTodoFields });
    if (result.success) {
      todos = result.data;  // Guaranteed same shape
    }
  }
</script>
```

## Common Mistakes

### Using Ash.read Directly

```elixir
# WRONG - Will cause Jason encoding errors
def index(conn, _params) do
  todos = Ash.read!(MyApp.Todo)

  conn
  |> assign_prop(:todos, todos)  # ERROR!
  |> render_inertia("TodoList")
end
```

### Wrong Pattern Matching

```elixir
# WRONG - Response is a map, not a tuple
case AshTypescript.run_typed_query(:todos, %{}, conn) do
  {:ok, data} -> data        # Will never match!
  {:error, _} -> []
end

# CORRECT
case AshTypescript.run_typed_query(:todos, %{}, conn) do
  %{"success" => true, "data" => data} -> data
  _ -> []
end
```

### String Keys for Arguments

```elixir
# WRONG - String keys for input
AshTypescript.run_typed_query(:todo_detail, %{"id" => id}, conn)

# CORRECT - Atom keys wrapped in :input
AshTypescript.run_typed_query(:todo_detail, %{input: %{id: id}}, conn)
```

### Keyword Lists for Pagination

```elixir
# WRONG - Keyword list
page_opts = [limit: 50, after: cursor]

# CORRECT - Map
page_opts = %{limit: 50, after: cursor}
```

## Next Steps

- [Field Selection](field-selection.md) - Dynamic field selection for RPC actions
- [Querying Data](querying-data.md) - Filtering, sorting, pagination
- [RPC Action Options](../features/rpc-action-options.md) - Load restrictions for shaping an action's loadable surface
- [Frontend Frameworks](../getting-started/frontend-frameworks.md) - Framework-specific setup
