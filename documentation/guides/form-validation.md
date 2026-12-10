<!--
SPDX-FileCopyrightText: 2025 Torkild G. Kjevik
SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>

SPDX-License-Identifier: MIT
-->

# Form Validation

AshTypescript provides two complementary validation mechanisms: client-side validation schemas (Zod or Valibot) for instant feedback and validation functions for server-side business logic.

## Two-Layer Validation Strategy

For optimal user experience, combine both validation layers:

1. **Zod Schemas** (client-side) - Instant feedback for type errors and basic constraints
2. **Validation Functions** (server-side) - Business logic, database constraints, complex rules

```typescript
import { createTodoZodSchema } from './ash_zod';
import { validateCreateTodo, createTodo, buildCSRFHeaders } from './ash_rpc';

async function handleSubmit(formData: unknown) {
  // Layer 1: Instant client-side validation
  const zodResult = createTodoZodSchema.safeParse(formData);
  if (!zodResult.success) {
    return { success: false, errors: zodResult.error.issues };
  }

  // Layer 2: Server-side validation (only if Zod passes)
  const serverResult = await validateCreateTodo({
    input: zodResult.data,
    headers: buildCSRFHeaders()
  });
  if (!serverResult.success) {
    return serverResult;
  }

  // Both passed - submit the form
  return await createTodo({
    fields: ["id", "title"],
    input: zodResult.data,
    headers: buildCSRFHeaders()
  });
}
```

## Zod Schemas

### Configuration

Enable Zod schema generation in your configuration:

```elixir
config :ash_typescript,
  generate_zod_schemas: true,  # Enable Zod schema generation
  zod_import_path: "zod",
  zod_schema_suffix: "ZodSchema"
```

### Generated Schemas

For each action with inputs, AshTypescript generates a Zod schema based on the action's inputs (accepted attributes and arguments):

```typescript
// Generated schema
export const createTodoZodSchema = z.object({
  title: z.string().min(1),
  description: z.string().min(1).nullable().optional(),
  priority: z.enum(["high", "low", "medium", "urgent"]).nullable().optional(),
  dueDate: z.iso.date().nullable().optional(),
  tags: z.array(z.string().min(1)).nullable().optional()
});
```

**Non-empty strings:** string fields get `min(1)` (Valibot: `minLength(1)`) whenever the Ash type has `allow_empty?: false` — the default for `:string` — including nullable/optional fields. This is deliberate: the server would silently convert `""` to `nil` on nullable fields, so rejecting `""` client-side surfaces the problem instead of storing an unintended `nil`. If a field should genuinely accept empty strings, declare `constraints: [allow_empty?: true]` on the attribute/argument and the `min(1)` disappears.

### Using Zod Schemas

#### Direct Validation

```typescript
import { createTodoZodSchema } from './ash_zod';

const input = {
  title: "New Todo",
  priority: "high"
};

const result = createTodoZodSchema.safeParse(input);

if (result.success) {
  console.log("Valid input:", result.data);
} else {
  result.error.issues.forEach(issue => {
    console.error(`${issue.path.join('.')}: ${issue.message}`);
  });
}
```

#### With React Hook Form

```typescript
import { createTodoZodSchema } from './ash_zod';
import { createTodo } from './ash_rpc';
import { useForm } from 'react-hook-form';
import { zodResolver } from '@hookform/resolvers/zod';
import { z } from 'zod';

type FormData = z.infer<typeof createTodoZodSchema>;

function TodoForm() {
  const { register, handleSubmit, formState: { errors } } = useForm<FormData>({
    resolver: zodResolver(createTodoZodSchema)
  });

  const onSubmit = async (data: FormData) => {
    const result = await createTodo({
      fields: ["id", "title"],
      input: data
    });

    if (result.success) {
      console.log("Created:", result.data);
    }
  };

  return (
    <form onSubmit={handleSubmit(onSubmit)}>
      <input {...register("title")} placeholder="Title" />
      {errors.title && <span className="error">{errors.title.message}</span>}

      <select {...register("priority")}>
        <option value="">Select priority</option>
        <option value="low">Low</option>
        <option value="medium">Medium</option>
        <option value="high">High</option>
      </select>
      {errors.priority && <span className="error">{errors.priority.message}</span>}

      <button type="submit">Create Todo</button>
    </form>
  );
}
```

#### Type Inference

```typescript
import { z } from 'zod';
import { createTodoZodSchema } from './ash_zod';

// Infer TypeScript type from Zod schema
type CreateTodoInput = z.infer<typeof createTodoZodSchema>;

const input: CreateTodoInput = {
  title: "New Todo",
  priority: "high"
  // TypeScript enforces the schema structure
};
```

## Validation Functions

### Configuration

Enable validation function generation in your configuration:

```elixir
config :ash_typescript,
  generate_validation_functions: true  # Enable validation functions
```

### Using Validation Functions

Validation functions perform server-side validation without executing the action:

```typescript
import {
  validateCreateTodo,
  createTodo,
  buildCSRFHeaders,
  type CreateTodoInput
} from './ash_rpc';

async function handleSubmit(formData: CreateTodoInput) {
  // Validate on server
  const validation = await validateCreateTodo({
    input: formData,
    headers: buildCSRFHeaders()
  });

  if (!validation.success) {
    validation.errors.forEach(error => {
      const field = error.fields[0] || 'form';
      showFieldError(field, interpolateMessage(error));
    });
    return;
  }

  // Validation passed - submit
  const result = await createTodo({
    fields: ["id", "title"],
    input: formData,
    headers: buildCSRFHeaders()
  });
}
```

Error messages are templates (`"attribute %{field} is required"`), so the
examples on this page show them through `interpolateMessage`, the helper from
[Message Interpolation](error-handling.md#message-interpolation) (or show
`error.shortMessage`).

Server-side validation builds the action's query, changeset or action input
with Ash directly (it doesn't use AshPhoenix) and reports errors with the same
types as running the action: a missing required input is `required` (message
`"attribute %{field} is required"` or `"argument %{field} is required"`, with
the client name in `vars.field` and `fields`), and a bad value is
`invalid_attribute` / `invalid_argument`. For update and destroy actions, the
target record is loaded with the RPC action's `read_action` (the primary read
action when unset), so a record that action doesn't return is `not_found`.

> Atomic validations on update/destroy actions only run when the action is
> executed, so a validation call can succeed where the real call then fails.
> Always handle errors from the action call itself too.

### Validation Response

```typescript
type ValidationResult =
  | { success: true }
  | { success: false; errors: AshRpcError[] };  // see Error Handling for AshRpcError
```

### Real-time Validation with Phoenix Channels

For real-time feedback, use channel-based validation. The `validate<Action>Channel` functions are generated only when both `generate_validation_functions: true` and `generate_phx_channel_rpc_actions: true` are set (see [Phoenix Channels](../features/phoenix-channels.md)):

```elixir
config :ash_typescript,
  generate_validation_functions: true,
  generate_phx_channel_rpc_actions: true
```

```typescript
import { Channel } from "phoenix";
import { validateCreateTodoChannel, type CreateTodoInput } from './ash_rpc';

let validationTimeout: ReturnType<typeof setTimeout>;

function onInputChange(channel: Channel, formData: CreateTodoInput) {
  clearTimeout(validationTimeout);

  validationTimeout = setTimeout(() => {
    validateCreateTodoChannel({
      channel,
      input: formData,
      resultHandler: (result) => {
        if (result.success) {
          clearAllErrors();
        } else {
          result.errors.forEach(error => {
            showFieldError(error.fields[0], interpolateMessage(error));
          });
        }
      },
      errorHandler: (error) => console.error("Channel error:", error),
      timeoutHandler: () => console.log("Validation timeout")
    });
  }, 300);  // Debounce 300ms
}
```

## Complete Form Example

Here's a complete React form with both validation layers:

```typescript
import { useState } from 'react';
import { z } from 'zod';
import { createTodoZodSchema } from './ash_zod';
import {
  validateCreateTodo,
  createTodo,
  buildCSRFHeaders
} from './ash_rpc';
import { interpolateMessage } from './errors'; // your Message Interpolation helper

type FormData = z.infer<typeof createTodoZodSchema>;
type FieldErrors = Partial<Record<keyof FormData | 'form', string>>;

export function TodoForm({ onSuccess }: { onSuccess: () => void }) {
  const [formData, setFormData] = useState<FormData>({ title: '' });
  const [errors, setErrors] = useState<FieldErrors>({});
  const [isSubmitting, setIsSubmitting] = useState(false);

  const handleChange = (field: keyof FormData, value: string) => {
    setFormData(prev => ({ ...prev, [field]: value }));
    // Clear field error on change
    setErrors(prev => ({ ...prev, [field]: undefined }));
  };

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setErrors({});

    // Layer 1: Client-side Zod validation
    const zodResult = createTodoZodSchema.safeParse(formData);
    if (!zodResult.success) {
      const fieldErrors: FieldErrors = {};
      zodResult.error.issues.forEach(issue => {
        const field = issue.path[0] as keyof FormData;
        fieldErrors[field] = issue.message;
      });
      setErrors(fieldErrors);
      return;
    }

    setIsSubmitting(true);

    try {
      // Layer 2: Server-side validation
      const validation = await validateCreateTodo({
        input: zodResult.data,
        headers: buildCSRFHeaders()
      });

      if (!validation.success) {
        const fieldErrors: FieldErrors = {};
        validation.errors.forEach(error => {
          const field = (error.fields[0] || 'form') as keyof FormData | 'form';
          fieldErrors[field] = interpolateMessage(error);
        });
        setErrors(fieldErrors);
        return;
      }

      // Submit
      const result = await createTodo({
        fields: ["id", "title"],
        input: zodResult.data,
        headers: buildCSRFHeaders()
      });

      if (result.success) {
        onSuccess();
      } else {
        const firstError = result.errors[0];
        setErrors({ form: firstError ? interpolateMessage(firstError) : 'Submission failed' });
      }
    } finally {
      setIsSubmitting(false);
    }
  };

  return (
    <form onSubmit={handleSubmit}>
      {errors.form && <div className="error-banner">{errors.form}</div>}

      <div className="field">
        <label htmlFor="title">Title</label>
        <input
          id="title"
          value={formData.title}
          onChange={e => handleChange('title', e.target.value)}
          disabled={isSubmitting}
        />
        {errors.title && <span className="error">{errors.title}</span>}
      </div>

      <div className="field">
        <label htmlFor="priority">Priority</label>
        <select
          id="priority"
          value={formData.priority || ''}
          onChange={e => handleChange('priority', e.target.value)}
          disabled={isSubmitting}
        >
          <option value="">Select...</option>
          <option value="low">Low</option>
          <option value="medium">Medium</option>
          <option value="high">High</option>
        </select>
        {errors.priority && <span className="error">{errors.priority}</span>}
      </div>

      <button type="submit" disabled={isSubmitting}>
        {isSubmitting ? 'Creating...' : 'Create Todo'}
      </button>
    </form>
  );
}
```

## When to Use Each Layer

| Validation Layer | Use For | Benefits |
|-----------------|---------|----------|
| **Zod (client)** | Required fields, types, enums, length limits | Instant feedback, no network delay, works offline |
| **Server validation** | Uniqueness, business rules, cross-field validation | Always current, catches all edge cases |

**Important**: Zod schemas cannot represent all Ash validations. Complex validations, database constraints, and business rules only exist on the server. Always combine both layers.

## Valibot Alternative

AshTypescript also supports [Valibot](https://valibot.dev/) as a lighter alternative to Zod. Enable it alongside or instead of Zod:

```elixir
config :ash_typescript,
  generate_valibot_schemas: true,
  valibot_import_path: "valibot",
  valibot_schema_suffix: "ValibotSchema"
```

Valibot schemas use pipe-based composition instead of method chaining:

```typescript
import { createTodoValibotSchema } from './ash_valibot';
import * as v from 'valibot';

const result = v.safeParse(createTodoValibotSchema, formData);
if (!result.success) {
  // Handle validation errors
}
```

Both Zod and Valibot can be enabled simultaneously — they generate into separate files (`ash_zod.ts` and `ash_valibot.ts`).

## Configuration Reference

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `generate_zod_schemas` | `boolean` | `false` | Generate Zod validation schemas |
| `zod_import_path` | `string` | `"zod"` | Import path for Zod library |
| `zod_schema_suffix` | `string` | `"ZodSchema"` | Suffix for schema names |
| `generate_valibot_schemas` | `boolean` | `false` | Generate Valibot validation schemas |
| `valibot_import_path` | `string` | `"valibot"` | Import path for Valibot library |
| `valibot_schema_suffix` | `string` | `"ValibotSchema"` | Suffix for schema names |
| `generate_validation_functions` | `boolean` | `false` | Generate server validation functions |
| `zod_import_into_generated` | `list` | `[]` | Extra imports for the generated Zod schema file |
| `valibot_import_into_generated` | `list` | `[]` | Extra imports for the generated Valibot schema file |

Custom Ash types get their schema from their constraints (for `Ash.Type.NewType`),
from their declared fields (for map-like types), from a `custom_types` entry in
the manifest module, or from their storage type (for hand-rolled scalars). See
[Custom Types](../advanced/custom-types.md#validation-schemas-for-custom-types)
for how to control that.

## Next Steps

- [Custom Types](../advanced/custom-types.md) - Control schemas for custom Ash types
- [Error Handling](error-handling.md) - Handle validation errors
- [CRUD Operations](crud-operations.md) - Complete CRUD patterns
- [Phoenix Channels](../features/phoenix-channels.md) - Real-time validation
- [Configuration Reference](../reference/configuration.md) - All configuration options
