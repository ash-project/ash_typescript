// SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs.contributors>
//
// SPDX-License-Identifier: MIT

// Schema Aliases Tests - shouldFail
// Schema positions referencing MoneyTypedMapSchema still need a sub-field selection.

import { listTasks, echoPrices } from "../generated";
import type { MoneyTypedMapSchema } from "../generated";

export const barePrice = await listTasks({
  // @ts-expect-error - price needs a sub-field selection
  fields: ["id", "price"],
});

export const barePrices = await listTasks({
  // @ts-expect-error - prices needs a sub-field selection
  fields: ["id", "prices"],
});

export const unknownPriceField = await listTasks({
  // @ts-expect-error - Money has no `value` field
  fields: ["id", { prices: ["value"] }],
});

export const unknownEchoField = await echoPrices({
  input: { prices: [] },
  // @ts-expect-error - Money has no `value` field
  fields: ["value"],
});

// @ts-expect-error - MoneyTypedMapSchema carries the field-selection markers
const noMarkers: MoneyTypedMapSchema = { currency: "EUR", amount: "1.00" };

console.log(noMarkers);
