<!--
SPDX-FileCopyrightText: 2025 Torkild G. Kjevik
SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>

SPDX-License-Identifier: MIT
-->

# Error Handling

This guide covers error handling patterns for AshTypescript, including client-side handling and server-side customization.

## Overview

All RPC functions return a discriminated union with `success: true` or `success: false`:

```typescript
if (result.success) {
  // TypeScript knows result.data exists
  console.log(result.data);
} else {
  // TypeScript knows result.errors exists
  console.error(result.errors);
}
```

This approach provides:
- **Explicit error handling** - Forces handling both success and error cases
- **Type safety** - TypeScript knows the exact shape of each branch
- **Predictable control flow** - Every server response, errors included, becomes `{ success, ... }` instead of a thrown exception
- **Rich error information** - Structured errors with field paths and metadata

A request that gets no response at all still rejects: the generated functions don't catch what `fetch` throws (offline, DNS or CORS failures, an aborted `signal`), nor a response body that isn't JSON. Wrap calls in `try`/`catch` where that matters. A response with a non-2xx status (a 403 from a missing CSRF token, a proxy's 502) becomes a `network_error`, unless its body is an RPC failure: when an action raises, the server answers with an error status (usually 500) and an RPC failure, whose errors you get like any other.

## Error Structure

Each error in the `errors` array has this structure:

```typescript
export type AshRpcError = {
  /** Machine-readable error type (e.g., "invalid_changes", "not_found") */
  type: string;
  /** Full error message (may contain template variables like %{key}) */
  message: string;
  /** Concise version of the message */
  shortMessage: string;
  /** Variables to interpolate into the message template */
  vars: Record<string, any>;
  /** List of affected field names (for field-level errors) */
  fields: string[];
  /** Path to the error location in the data structure (array indexes are numbers) */
  path: Array<string | number>;
  /** Optional map with extra details (e.g., suggestions, hints) */
  details?: Record<string, any>;
  /** Correlation ID for an error whose details were withheld */
  errorId?: string;
}
```

Array indexes in `path` are numbers: an error on the second item of an `items` input arrives as `path: ["items", 1, "name"]`.

### Correlation IDs

When an Ash error (such as your own `Splode` error module) has no
`AshRpc.Error` implementation, or an error handler raised while handling an
error (see [Custom Error Handlers](#custom-error-handlers)), the client gets an
`internal_error` with the details withheld — the full error goes to the server log instead, keyed by a
generated UUID. That UUID is sent as `errorId` (and also appears in
`message`), so you can show it to the user and match their report to the log
entry:

```typescript
if (!result.success) {
  const internal = result.errors.find(e => e.type === "internal_error");
  if (internal?.errorId) {
    showSupportDialog(`Something went wrong. Reference: ${internal.errorId}`);
  }
}
```

Other unexpected failures are sent and logged the same way: a plain exception
such as `RuntimeError`, an error string or tuple your action returns
(`{:error, "boom"}`), a plain map, a struct that isn't an exception, or a term
inside a Reactor step error. Over HTTP, an exception is answered with an error
status (usually 500), an error the action returns with 200. With
`show_raised_errors?/0` on in the endpoint's
[RPC profile](#showing-error-details-in-development), they are `unknown_error`
with the exception's own message and no `errorId`.

Validation errors don't carry an `errorId` — they're fully described by `type`,
`message` and `fields`, and nothing was withheld. To give every error an ID,
implement the protocol for your own error types and set one yourself.

## Common Error Types

| Type | Description |
|------|-------------|
| `not_found` | Resource or record not found |
| `required` | Required attribute or argument missing (from both `run_action` and validation) |
| `invalid_attribute` | Invalid attribute value |
| `invalid_argument` | Invalid action argument (e.g. a value that fails to cast) |
| `forbidden` | Authorization failure |
| `forbidden_field` | A field the actor may not use in a filter, sort or expression. A selected field hidden by a field policy is not an error: it comes back as `null` |
| `invalid_changes` | Invalid changeset |
| `load_not_allowed` | Requested field not in `allowed_loads` |
| `load_denied` | Requested field in `denied_loads` |
| `invalid_identity` | The `identity` keys match no configured identity (`details.expectedKeys` / `details.providedKeys`), a primary key was sent to an action without a primary-key identity, or an identity value isn't a scalar |
| `unknown_field` | A field, sort or filter name that isn't a client name of the resource, or a field that isn't accessible |
| `unknown_input` | An input key (at any depth) that isn't a client name of the action's inputs or of the value's type |
| `unknown_filter_operator` | A filter operator the field doesn't support (`vars.operator`) |
| `invalid_filter_value` | A filter value the field's type can't cast, at the operator's path |
| `invalid_filter` | A filter statement that isn't an object of fields (a boolean, string, number or `null`), at its path |
| `invalid_field_selection` | A selection the value can't take, such as a calculation selected in an aggregate's value or under a field of a typed map or struct (`vars.fieldType` `"aggregate"` / `"typed value"`, `vars.field`) |
| `action_not_found` | The request names no RPC action the server knows: usually a stale client, so regenerate it |
| `missing_identity` | An update or destroy call without an `identity` (`details.expectedKeys`) |
| `missing_required_input` | A `getBy` call without all of its fields (`fields` lists the missing ones) |
| `get_by_not_supported` | A `getBy` sent to an action that has no `get_by` |
| `tenant_required` | The resource is multitenant and the request has no tenant |
| `invalid_page` / `invalid_keyset` | A `page` the action can't take, or a keyset cursor (`after` / `before`) that doesn't decode |
| `filter_not_supported` / `sort_not_supported` / `pagination_not_supported` | A `filter`, `sort` or `page` the action can't take: disabled with `enable_filter?` / `enable_sort?` (`details.reason: "disabled"`), or not a list read or without pagination (`"unsupported"`); see [Querying Data](querying-data.md) |
| `pagination_required` | `page: false` on an action whose pagination is required; see [Querying Data](querying-data.md) |
| `invalid_sort` / `unsortable_field` | A `sort` that isn't a string or a list of strings, or a field that can't be sorted on (`vars.field`) |
| `unknown_metadata_fields` | A `metadataFields` entry that isn't a metadata field the action exposes (misses in `fields`, allowed names in `details.allowedFields`) |
| `unknown_error` | Unexpected error, sent with its own message because `show_raised_errors?/0` is on in the endpoint's RPC profile (otherwise `internal_error`) |
| `internal_error` | Error details withheld; see `errorId` in the server log |
| `network_error` | The HTTP response wasn't 2xx and its body wasn't an RPC failure (built by the generated client; `vars.statusCode`, `vars.statusText`) |
| `authentication_failed` | Sign-in failed (requires `ash_authentication`) |
| `invalid_token` | Token was missing, expired or revoked (requires `ash_authentication`) |

The last two are only produced when `ash_authentication` is a dependency of your
app; the `ash_rpc` runtime declares it as an optional dependency and implements
the error protocol for `AshAuthentication.Errors.AuthenticationFailed` and
`AshAuthentication.Errors.InvalidToken` when it is present. Without it those
exceptions never occur in the first place.

The table isn't complete: the union errors (`requires_field_selection`,
`invalid_union_input`, `unknown_union_field`) are in
[Union Types](../advanced/union-types.md).

## Showing Error Details in Development

By default, errors leave out text meant for developers. An
[RPC profile of your own](../reference/configuration.md#your-own-profile) can
send it, which helps in development:

| Callback | When `true` |
|----------|-------------|
| `show_error_details?/0` | Adds text for developers: `details.hint` on request errors a stale client can cause, `details.suggestion` and `details.expected`. Some of Ash's own messages are sent as they are, instead of a fixed one such as `"Not found"` |
| `show_policy_breakdowns?/0` | `forbidden` errors carry Ash's policy breakdown as their `message` |
| `show_raised_errors?/0` | Errors whose details are otherwise withheld (`internal_error`) carry the exception's own message: a crash or an error that isn't an Ash error is `unknown_error`, and another error without an `AshRpc.Error` implementation has its exception's name as `type` |

No other error's `type`, `fields` or `path` depends on them. The installer
creates a profile that turns all three on with one key, set only in
`config/dev.exs`:

```elixir
# config/dev.exs
config :my_app, rpc_debug_errors?: true
```

## Basic Error Handling

```typescript
import { createTodo, buildCSRFHeaders } from './ash_rpc';

const result = await createTodo({
  fields: ["id", "title"],
  input: { title: "New Todo" },
  headers: buildCSRFHeaders()
});

if (result.success) {
  console.log("Created:", result.data);
} else {
  result.errors.forEach(error => {
    console.error(`${error.type}: ${error.message}`);
    if (error.fields.length > 0) {
      console.error(`Fields: ${error.fields.join(', ')}`);
    }
  });
}
```

## Field-Specific Errors

Extract errors for specific fields:

```typescript
function getFieldError(
  errors: AshRpcError[],
  fieldName: string
): AshRpcError | undefined {
  return errors.find(e => e.fields.includes(fieldName));
}

const result = await createTodo({
  fields: ["id", "title"],
  input: { title: "", dueDate: "invalid-date" }
});

if (!result.success) {
  const titleError = getFieldError(result.errors, "title");
  const dueDateError = getFieldError(result.errors, "dueDate");

  if (titleError) {
    setFieldError("title", interpolateMessage(titleError));
  }
  if (dueDateError) {
    setFieldError("dueDate", interpolateMessage(dueDateError));
  }
}
```

## Error Categories

Categorize errors for different handling strategies:

```typescript
type ErrorCategory = "validation" | "auth" | "not_found" | "network" | "other";

function categorizeError(error: AshRpcError): ErrorCategory {
  switch (error.type) {
    case "required":
    case "invalid_attribute":
    case "invalid_argument":
    case "invalid_changes":
      return "validation";

    case "forbidden":
    case "forbidden_field":
      return "auth";

    case "not_found":
      return "not_found";

    case "network_error":
      return "network";

    default:
      return "other";
  }
}

// Usage
if (!result.success) {
  const categories = result.errors.map(categorizeError);

  if (categories.includes("auth")) {
    redirectToLogin();
  } else if (categories.includes("validation")) {
    showValidationErrors(result.errors);
  } else if (categories.includes("not_found")) {
    show404Page();
  }
}
```

## Message Interpolation

Error messages may contain template variables. Interpolate them for display:

```typescript
function interpolateMessage(error: AshRpcError): string {
  let message = error.message;
  if (error.vars) {
    Object.entries(error.vars).forEach(([key, value]) => {
      message = message.replace(`%{${key}}`, String(value));
    });
  }
  return message;
}

// Example: "Field %{field} is required" with vars: {field: "email"}
// Result: "Field email is required"
```

Placeholder names always match the keys in `vars`, whatever
`output_field_formatter` is configured — a multi-word variable is renamed in the
template and in `vars` together, so `%{actionName}` arrives alongside
`vars.actionName` under the default `:camel_case`. Looking up each `vars` key in
the message, as above, is therefore always sufficient.

The same holds for placeholders in `details` strings (such as `suggestion`), and
for typed controller route errors, which use this identical shape — see
[Typed Controllers](typed-controllers.md#error-responses).

## User-Friendly Messages

Transform technical errors into user-friendly messages:

```typescript
function getUserMessage(error: AshRpcError): string {
  switch (error.type) {
    case "required":
      return `Please fill in the ${error.fields[0] || 'required'} field.`;
    case "not_found":
      return "The requested item could not be found.";
    case "forbidden":
      return "You don't have permission to perform this action.";
    case "load_not_allowed":
    case "load_denied":
      return "Some requested data is not available.";
    default:
      return "An error occurred. Please try again.";
  }
}
```

## Retry Logic

Implement retry for transient failures. A transient failure shows up two ways: a `network_error` (a non-2xx response that isn't an RPC response, such as a proxy's 502) or a rejected promise (no response at all), so the helper handles both. An action that raised is an `internal_error`. It isn't retried here, since the action may have done part of its work:

```typescript
async function withRetry<T extends { success: boolean; errors?: AshRpcError[] }>(
  fn: () => Promise<T>,
  maxRetries = 3
): Promise<T> {
  for (let attempt = 0; ; attempt++) {
    try {
      const result = await fn();

      // Only retry network errors
      const isRetryable =
        !result.success && result.errors?.some(e => e.type === "network_error");

      if (!isRetryable || attempt === maxRetries) return result;
    } catch (error) {
      // fetch rejected: offline, DNS, CORS, or an aborted signal
      if (attempt === maxRetries) throw error;
    }

    // Exponential backoff
    await new Promise(r => setTimeout(r, 1000 * Math.pow(2, attempt)));
  }
}

// Usage
const result = await withRetry(() =>
  listTodos({ fields: ["id", "title"] })
);
```

## Global Error Handling

For global error handling across all RPC calls, use **[Lifecycle Hooks](../features/lifecycle-hooks.md)** instead of wrapper functions. Configure an `afterRequest` hook once, and it automatically runs after every HTTP RPC action call (`validate*` functions use `rpc_validation_after_request_hook`, channel functions the channel hooks):

```elixir
# config/config.exs
config :ash_typescript,
  rpc_action_after_request_hook: "RpcHooks.afterRequest"
```

See [Global Error Handling with Lifecycle Hooks](#global-error-handling-with-lifecycle-hooks) below for the complete implementation.

## Global Error Handling with Lifecycle Hooks

For global error handling (logging, monitoring, auth redirects), use [Lifecycle Hooks](../features/lifecycle-hooks.md). The `afterRequest` hook receives the result and can perform side effects:

```elixir
# config/config.exs
config :ash_typescript,
  rpc_action_after_request_hook: "RpcHooks.afterRequest",
  import_into_generated: [
    %{import_name: "RpcHooks", file: "assets/js/rpcHooks.ts"}
  ]
```

```typescript
// rpcHooks.ts
import type { ActionConfig } from './ash_rpc';

export async function afterRequest(
  actionName: string,
  response: Response,
  result: any | null,
  config: ActionConfig
): Promise<void> {
  // No RPC response: a proxy's error page, a CSRF 403
  if (result === null) {
    console.error(`[RPC] ${actionName} failed:`, response.status);
    return;
  }

  // Handle RPC errors, also those of an action that raised (status 500)
  if (!result.success) {
    result.errors?.forEach((error: any) => {
      // Log to monitoring service
      console.error(`[RPC] ${actionName} error:`, error);

      // Global auth error handling
      if (error.type === "forbidden") {
        // Redirect to login, show session expired message, etc.
        window.location.href = "/login";
      }
    });
  }
}
```

This approach centralizes error handling without needing wrapper functions around every RPC call.

## Custom Error Protocol

For custom Ash errors, implement the `AshRpc.Error` protocol:

```elixir
defmodule MyApp.CustomError do
  use Splode.Error, fields: [:field, :reason], class: :invalid

  def message(error) do
    "Custom validation failed for #{error.field}: #{error.reason}"
  end
end

defimpl AshRpc.Error, for: MyApp.CustomError do
  def to_error(error) do
    %{
      message: "Field %{field} failed validation: %{reason}",
      short_message: "Validation failed",
      type: "custom_validation_error",
      vars: %{field: error.field, reason: error.reason},
      fields: [error.field],
      path: []
    }
  end
end
```

## Custom Error Handlers

Each domain's `typescript_rpc` section can set an `error_handler` that
post-processes the error maps of that domain's actions (after the
`AshRpc.Error` protocol has run) before they are sent to the client. Return a
modified map, or `nil` to drop the error:

```elixir
defmodule MyApp.CustomErrorHandler do
  @behaviour AshRpc.ErrorHandler

  @impl true
  def handle_error(error, _context) do
    # the second argument is the request's Ash context map (see below)
    Map.put(error, :short_message, translate(error.short_message))
  end

  defp translate(message), do: message
end

defmodule MyApp.Domain do
  use Ash.Domain, extensions: [AshTypescript.Rpc]

  typescript_rpc do
    error_handler MyApp.CustomErrorHandler
    # or: error_handler {MyApp.CustomErrorHandler, :handle_error, []}
  end
end
```

A resource can also define `handle_rpc_error(error, context)`. It runs first,
for that resource's actions, with the same arguments as the domain handler;
returning `nil` drops the error before the domain's `error_handler` sees it:

```elixir
defmodule MyApp.Todo do
  use Ash.Resource, domain: MyApp.Domain, extensions: [AshTypescript.Resource]

  def handle_rpc_error(%{type: "forbidden"} = error, _context),
    do: Map.put(error, :message, "You can't change this todo")

  def handle_rpc_error(error, _context), do: error
end
```

The handlers apply to the errors of building and running the action, in both
`validate_action` and `run_action`: the errors it returns (`forbidden`,
`not_found`, ...) and an exception it raises (a plain one arrives as an
`internal_error`). The default is `AshRpc.DefaultErrorHandler`, which returns
errors unchanged. They don't see the errors the runtime reports while parsing
the request (`action_not_found`, `unknown_input`, field-selection errors,
`load_denied`, ...), nor an exception raised there. Errors found inside a `filter` or `sort` value do reach them,
because they become Ash errors on the query. Redacting in a handler therefore
covers the action's own errors and those of `filter` and `sort`, not the
request-parsing errors.

A handler that raises (or throws) fails closed: the error it was handling is
logged with a generated error ID and replaced by an `internal_error` carrying
that `errorId` (see [Correlation IDs](#correlation-ids)), never sent
unredacted. A bug in a domain's handler therefore turns that domain's errors
into `internal_error`s.

The `context` argument is the request's Ash context map: the
`Ash.PlugHelpers` context on a conn, the `ash_context` assign on a socket, or
the `context` of an `%AshRpc.Context{}`. The domain isn't in the context; each
domain's `error_handler` handles that domain's errors.

To see more of an error while developing, such as Ash's policy breakdown, see
[Showing Error Details in Development](#showing-error-details-in-development).

## Phoenix Channel Errors

Channel-based RPC uses callbacks for error handling:

```typescript
import { createTodoChannel } from './ash_rpc';

createTodoChannel({
  channel: myChannel,
  fields: ["id", "title"],
  input: { title: "New Todo" },

  resultHandler: (result) => {
    if (result.success) {
      console.log("Created:", result.data);
    } else {
      // Handle application errors
      result.errors.forEach(error => {
        console.error(`${error.type}: ${error.message}`);
      });
    }
  },

  errorHandler: (error) => {
    // An {:error, ...} reply from the channel: with `use AshRpc.Channel`,
    // only for an unknown event (or from your own handle_in/3)
    console.error("Channel error:", error);
  },

  timeoutHandler: () => {
    // No reply in time, which is also how connection problems show up
    console.error("Request timed out");
  }
});
```

`AshRpc.Channel` replies `{:ok, result}` to `run` and `validate`, so application errors arrive in `resultHandler`. A dropped connection, or a channel whose join hasn't completed, gets no reply, so it reaches `timeoutHandler`, not `errorHandler`. On a channel whose `join()` was never called, Phoenix's `push` throws: the promise the channel function returns rejects and none of the handlers is called, so join the channel before calling a channel function (and `await` the call or add a `.catch` where that can happen).

## Best Practices

1. **Always handle both cases** - Never assume success
2. **Log detailed errors** - Log full error objects for debugging
3. **Show user-friendly messages** - Transform technical errors for users
4. **Use field paths** - Highlight specific fields with errors
5. **Implement retry logic** - Retry transient network failures
6. **Handle auth errors globally** - Redirect to login when needed

## Next Steps

- [Form Validation](form-validation.md) - Client-side validation with Zod
- [Lifecycle Hooks](../features/lifecycle-hooks.md) - Global request/response handling
- [Phoenix Channels](../features/phoenix-channels.md) - Real-time error handling
- [Troubleshooting](../reference/troubleshooting.md) - Common issues and solutions
