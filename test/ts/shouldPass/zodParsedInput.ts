// SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs.contributors>
//
// SPDX-License-Identifier: MIT

// Parsed schema output as input - shouldPass
// A Zod or Valibot schema's parsed output types its optional keys as
// `T | undefined`. The generated input types accept that, also under
// --exactOptionalPropertyTypes, so parsed form values go straight to the
// generated functions.

import * as v from "valibot";
import { createTodo, validateCreateTodo } from "../generated";
import { search, searchPath } from "../generated_routes";
import { createTodoZodSchema, searchZodSchema } from "../ash_zod";
import { createTodoValibotSchema, searchValibotSchema } from "../ash_valibot";

export async function submitParsedTodo(raw: unknown) {
  const data = createTodoZodSchema.parse(raw);
  await validateCreateTodo({ input: data });
  return createTodo({ input: data, fields: ["id"] });
}

export async function submitSafeParsedTodo(raw: unknown) {
  const result = createTodoZodSchema.safeParse(raw);
  if (!result.success) return null;
  return createTodo({ input: result.data, fields: ["id", "title"] });
}

export async function submitValibotParsedTodo(raw: unknown) {
  const data = v.parse(createTodoValibotSchema, raw);
  return createTodo({ input: data, fields: ["id"] });
}

export function parsedSearchPath(formValues: unknown): string {
  return searchPath(searchZodSchema.parse(formValues));
}

export async function parsedSearch(formValues: unknown) {
  return search(v.parse(searchValibotSchema, formValues));
}
