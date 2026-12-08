// SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
//
// SPDX-License-Identifier: MIT

// The date/time, duration and UUID schemas accept exactly the strings Ash
// casts: every `accept` value of fixtures/stringTypeValues.json passes and
// every `reject` value fails (the table is checked against Ash by
// test/ash_typescript/rpc/string_type_values_test.exs).

import { acceptTemporalValuesZodSchema } from "../../ash_zod";
import table from "../../fixtures/stringTypeValues.json";

type Row = { type: string; accept: string[]; reject: string[] };

export function testStringTypeValuesMatchAsh() {
  const shape = acceptTemporalValuesZodSchema.shape as Record<string, { safeParse(v: unknown): { success: boolean } }>;
  const wrong: string[] = [];

  for (const [field, row] of Object.entries(table as Record<string, Row | string>)) {
    if (typeof row === "string") continue;
    const schema = shape[field];
    if (!schema) throw new Error(`acceptTemporalValuesZodSchema has no ${field}`);

    for (const value of row.accept)
      if (!schema.safeParse(value).success) wrong.push(`${field} (${row.type}) rejects ${JSON.stringify(value)}`);
    for (const value of row.reject)
      if (schema.safeParse(value).success) wrong.push(`${field} (${row.type}) accepts ${JSON.stringify(value)}`);
  }

  if (wrong.length > 0) throw new Error(`Schemas disagree with Ash:\n  ${wrong.join("\n  ")}`);
}
