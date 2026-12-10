// SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
//
// SPDX-License-Identifier: MIT

// The date/time, duration and UUID schemas accept exactly the strings Ash
// casts: every `accept` value of fixtures/stringTypeValues.json passes and
// every `reject` value fails (the table is checked against Ash by
// test/ash_typescript/rpc/string_type_values_test.exs).

import * as v from "valibot";
import { acceptTemporalValuesValibotSchema } from "../../ash_valibot";
import table from "../../fixtures/stringTypeValues.json";

type Row = { type: string; accept: string[]; reject: string[] };

export function testStringTypeValuesMatchAsh() {
  const entries = acceptTemporalValuesValibotSchema.entries as Record<string, v.GenericSchema>;
  const wrong: string[] = [];

  for (const [field, row] of Object.entries(table as Record<string, Row | string>)) {
    if (typeof row === "string") continue;
    const schema = entries[field];
    if (!schema) throw new Error(`acceptTemporalValuesValibotSchema has no ${field}`);

    for (const value of row.accept)
      if (!v.safeParse(schema, value).success) wrong.push(`${field} (${row.type}) rejects ${JSON.stringify(value)}`);
    for (const value of row.reject)
      if (v.safeParse(schema, value).success) wrong.push(`${field} (${row.type}) accepts ${JSON.stringify(value)}`);
  }

  if (wrong.length > 0) throw new Error(`Schemas disagree with Ash:\n  ${wrong.join("\n  ")}`);
}
