// SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs.contributors>
//
// SPDX-License-Identifier: MIT

// Schema Aliases Tests - shouldPass
// Aliased map-like types (Money) get a schema alias (MoneyTypedMapSchema): their
// fields plus the field-selection markers. Schema positions reference it
// (fields, arrays as `MoneyTypedMapSchema & { __array: true }`, union members), and
// field selection infers exactly what the inline shape inferred.

import { listTasks, echoPrices } from "../generated";
import type {
  Decimal,
  InferResult,
  Money,
  MoneyTypedMapSchema,
  TaskResourceSchema,
  UnifiedFieldSelection,
} from "../generated";

type Equal<A, B> =
  (<T>() => T extends A ? 1 : 2) extends <T>() => T extends B ? 1 : 2
    ? true
    : false;
type Expect<T extends true> = T;

// The inline shape schema positions had before the alias.
type InlineMoney = {
  currency: string;
  amount: Decimal;
  __type: "TypedMap";
  __primitiveFields: "currency" | "amount";
};

// Task's schema with the Money positions written inline.
type InlineTaskSchema = Omit<
  TaskResourceSchema,
  "price" | "prices" | "priceOrLabel"
> & {
  price: InlineMoney | null;
  prices: { __array: true } & InlineMoney | null;
  priceOrLabel: {
    __type: "Union";
    __primitiveFields: "label";
    money?: InlineMoney;
    label?: string;
  } | null;
};

export type SchemaIsInlineShape = Expect<Equal<MoneyTypedMapSchema, InlineMoney>>;

type Selection = [
  "id",
  { price: ["currency"] },
  { prices: ["currency", "amount"] },
  { priceOrLabel: [{ money: ["amount"] }, "label"] },
];


// Selecting sub-fields of a Money field, of an array of Money and of a
// Money union member infers the same type as with the inline shape.
export type SameInference = Expect<
  Equal<
    InferResult<TaskResourceSchema, Selection>,
    InferResult<InlineTaskSchema, Selection>
  >
>;

// The inferred types themselves, for the Money fields.
type MoneySelection = [
  "id",
  { price: ["currency"] },
  { prices: ["currency", "amount"] },
];

type Expected = {
  id: string;
  price: { currency: string } | null;
  prices: Array<{ currency: string; amount: Decimal }> | null;
};

type Inferred = InferResult<TaskResourceSchema, MoneySelection>;
export type ExpectedInference = Expect<
  [Inferred, Expected] extends [Expected, Inferred] ? true : false
>;

export const pricesTest = await listTasks({
  fields: [
    "id",
    { price: ["currency"] },
    { prices: ["currency", "amount"] },
    { priceOrLabel: [{ money: ["amount"] }, "label"] },
  ],
});

if (pricesTest.success) {
  for (const task of pricesTest.data) {
    const price: { currency: string } | null = task.price;
    const prices: Array<{ currency: string; amount: Decimal }> | null =
      task.prices;
    console.log(price, prices, task.priceOrLabel);
  }
}

// A generic action returning an array of Money selects into MoneyTypedMapSchema.
const money: Money = { currency: "EUR", amount: "1.00" };

export const echoPricesTest = await echoPrices({
  input: { prices: [money] },
  fields: ["currency", "amount"],
});

if (echoPricesTest.success) {
  const echoed: Array<Money> = echoPricesTest.data;
  console.log(echoed);
}

// A hand-written MoneyTypedMapSchema works where a resource schema expects the
// inline shape, and the other way round.
const handWritten: MoneyTypedMapSchema = {
  currency: "EUR",
  amount: "1.00",
  __type: "TypedMap",
  __primitiveFields: "currency",
};

const asInline: InlineMoney = handWritten;
const asFieldValue: TaskResourceSchema["price"] = handWritten;
const asArrayValue: InlineTaskSchema["prices"] = {
  ...handWritten,
  __array: true,
};
const asAliasedArrayValue: TaskResourceSchema["prices"] = asArrayValue;

export type InlineSelectionAccepted = UnifiedFieldSelection<MoneyTypedMapSchema>;
export const inlineSelection: UnifiedFieldSelection<InlineMoney>[] = [
  "currency",
] satisfies UnifiedFieldSelection<MoneyTypedMapSchema>[];

console.log(asInline, asFieldValue, asAliasedArrayValue);
