// SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs.contributors>
//
// SPDX-License-Identifier: MIT

// Readonly field selections - shouldPass
//
// A selection kept in an `as const` constant is a readonly tuple, nested
// lists included. Each one is accepted wherever a selection list goes and
// infers the same result as the equivalent mutable selection.

import { Channel } from "phoenix";
import {
  getTaskStats,
  listInputParsing,
  listSubfieldItems,
  listTodos,
  listTodosChannel,
  quotePrice,
} from "../generated";
import type {
  InferListTodosResult,
  ListTodosConfig,
  ListTodosFields,
} from "../generated";
import type { InferResult, TodoResourceSchema } from "../ash_types";

// Exact type equality: unlike mutual assignability, `any`, optional keys and
// widened types don't pass.
type Equal<A, B> =
  (<T>() => T extends A ? 1 : 2) extends <T>() => T extends B ? 1 : 2
    ? true
    : false;

// A constant with a nested custom type sub-field list, passed directly.
const PRICE_FIELDS = ["id", { price: ["currency", "amount"] }] as const;

export const readonlyPrice = await listSubfieldItems({ fields: PRICE_FIELDS });
export const mutablePrice = await listSubfieldItems({
  fields: ["id", { price: ["currency", "amount"] }],
});

if (readonlyPrice.success && mutablePrice.success) {
  const _same: Equal<typeof readonlyPrice.data, typeof mutablePrice.data> =
    true;
}

// The same constant spread into a larger selection.
export const spreadPrice = await listSubfieldItems({
  fields: [...PRICE_FIELDS, "name"],
});
export const mutableSpreadPrice = await listSubfieldItems({
  fields: ["id", { price: ["currency", "amount"] }, "name"],
});

if (spreadPrice.success && mutableSpreadPrice.success) {
  const _same: Equal<
    typeof spreadPrice.data,
    typeof mutableSpreadPrice.data
  > = true;
}

// Constants of each nested kind, used inside another selection.
const USER_FIELDS = ["id", "name"] as const;
const COMMENT_FIELDS = ["id", { user: USER_FIELDS }] as const;
const METADATA_FIELDS = ["category", "priorityScore"] as const;
const OPTIONS_FIELDS = ["priority", "category"] as const;
const TEXT_FIELDS = ["text", "wordCount"] as const;
const CONTENT_FIELDS = ["note", { text: TEXT_FIELDS }] as const;
const SELF_FIELDS = ["id", { user: USER_FIELDS }] as const;
const MONEY_FIELDS = ["amount"] as const;

export const readonlyNested = await listTodos({
  fields: [
    "id",
    { user: USER_FIELDS },
    { comments: COMMENT_FIELDS },
    { metadata: METADATA_FIELDS },
    { options: OPTIONS_FIELDS },
    { content: CONTENT_FIELDS },
    { self: { args: { prefix: "a" }, fields: SELF_FIELDS } },
  ],
});
export const mutableNested = await listTodos({
  fields: [
    "id",
    { user: ["id", "name"] },
    { comments: ["id", { user: ["id", "name"] }] },
    { metadata: ["category", "priorityScore"] },
    { options: ["priority", "category"] },
    { content: ["note", { text: ["text", "wordCount"] }] },
    { self: { args: { prefix: "a" }, fields: ["id", { user: ["id", "name"] }] } },
  ],
});

if (readonlyNested.success && mutableNested.success) {
  const _same: Equal<typeof readonlyNested.data, typeof mutableNested.data> =
    true;
}

// The fields of a relationship query envelope.
export const readonlyEnvelope = await listTodos({
  fields: ["id", { comments: { fields: COMMENT_FIELDS, limit: 5 } }],
});
export const mutableEnvelope = await listTodos({
  fields: [
    "id",
    { comments: { fields: ["id", { user: ["id", "name"] }], limit: 5 } },
  ],
});

if (readonlyEnvelope.success && mutableEnvelope.success) {
  const _same: Equal<
    typeof readonlyEnvelope.data,
    typeof mutableEnvelope.data
  > = true;
}

// A custom type sub-field list inside a relationship, and the fields of a
// calculation with arguments returning a custom type.
const OFFER_FIELDS = [{ price: MONEY_FIELDS }] as const;
const PICK_FIELDS = ["accentColor"] as const;

export const readonlySubfields = await listSubfieldItems({
  fields: [
    { offers: OFFER_FIELDS },
    { pickPalette: { args: { pick: "second" }, fields: PICK_FIELDS } },
  ],
});
export const mutableSubfields = await listSubfieldItems({
  fields: [
    { offers: [{ price: ["amount"] }] },
    { pickPalette: { args: { pick: "second" }, fields: ["accentColor"] } },
  ],
});

if (readonlySubfields.success && mutableSubfields.success) {
  const _same: Equal<
    typeof readonlySubfields.data,
    typeof mutableSubfields.data
  > = true;
}

// The fields of a generic action result: a typed struct and a custom type.
const STATS_FIELDS = ["totalCount", "completed"] as const;

export const readonlyStats = await getTaskStats({
  input: { taskId: "123e4567-e89b-12d3-a456-426614174000" },
  fields: STATS_FIELDS,
});
export const mutableStats = await getTaskStats({
  input: { taskId: "123e4567-e89b-12d3-a456-426614174000" },
  fields: ["totalCount", "completed"],
});

if (readonlyStats.success && mutableStats.success) {
  const _same: Equal<typeof readonlyStats.data, typeof mutableStats.data> =
    true;
}

export const readonlyQuote = await quotePrice({
  fields: MONEY_FIELDS,
});
export const mutableQuote = await quotePrice({
  fields: ["amount"],
});

if (readonlyQuote.success && mutableQuote.success) {
  const _same: Equal<typeof readonlyQuote.data, typeof mutableQuote.data> =
    true;
}

// Paginated results, top level and nested.
export const readonlyPaged = await listTodos({
  fields: ["id", { comments: { fields: COMMENT_FIELDS, page: { limit: 5 } } }],
  page: { limit: 10 },
});
export const mutablePaged = await listTodos({
  fields: [
    "id",
    { comments: { fields: ["id", { user: ["id", "name"] }], page: { limit: 5 } } },
  ],
  page: { limit: 10 },
});

// The page types carry the selection as a type argument, and an inline
// mutable selection in an envelope widens to an array of a union, so compare
// the records they infer.
if (readonlyPaged.success && mutablePaged.success) {
  type ReadonlyComment =
    (typeof readonlyPaged.data.results)[number]["comments"]["results"][number];
  type MutableComment =
    (typeof mutablePaged.data.results)[number]["comments"]["results"][number];
  const _same: Equal<ReadonlyComment, MutableComment> = true;
  const _type: "keyset" = readonlyPaged.data.type;
}

// `as const satisfies`, as before.
const SATISFIES_FIELDS = [
  "id",
  { user: ["name"] },
] as const satisfies ListTodosFields;

export const satisfiesTodos = await listTodos({ fields: SATISFIES_FIELDS });

if (satisfiesTodos.success) {
  const _name: string = satisfiesTodos.data[0].user.name;
}

// A plain mutable array, as before.
const mutableFields: ListTodosFields = ["id", { user: ["name"] }];
mutableFields.push("title");

export const mutableTodos = await listTodos({ fields: mutableFields });

// InferResult takes a readonly selection too.
type ReadonlyTodo = InferResult<TodoResourceSchema, typeof SATISFIES_FIELDS>;
type MutableTodo = InferResult<TodoResourceSchema, ["id", { user: ["name"] }]>;
const _inferResult: Equal<ReadonlyTodo, MutableTodo> = true;

// Custom type sub-field lists inside a union member and a typed map, and on
// an array field.
const CHOICE_FIELDS = [{ money: MONEY_FIELDS }, "label"] as const;
const DETAILS_FIELDS = [{ price: MONEY_FIELDS }, "note"] as const;
const COORDS_FIELDS = ["lat"] as const;

export const readonlyNestedSubfields = await listSubfieldItems({
  fields: [
    "id",
    { choice: CHOICE_FIELDS },
    { details: DETAILS_FIELDS },
    { coordsList: COORDS_FIELDS },
  ],
});
export const mutableNestedSubfields = await listSubfieldItems({
  fields: [
    "id",
    { choice: [{ money: ["amount"] }, "label"] },
    { details: [{ price: ["amount"] }, "note"] },
    { coordsList: ["lat"] },
  ],
});

if (readonlyNestedSubfields.success && mutableNestedSubfields.success) {
  const _same: Equal<
    typeof readonlyNestedSubfields.data,
    typeof mutableNestedSubfields.data
  > = true;
}

// A typed map union member, and an array of unions.
const DATA_FIELDS = ["itemCount"] as const;
const ATTACHMENT_FIELDS = ["note", { link: ["url"] }] as const;

export const readonlyUnionMembers = await listInputParsing({
  fields: [
    "id",
    { content: [{ data: DATA_FIELDS }, "simpleValue"] },
    { attachments: ATTACHMENT_FIELDS },
  ],
});
export const mutableUnionMembers = await listInputParsing({
  fields: [
    "id",
    { content: [{ data: ["itemCount"] }, "simpleValue"] },
    { attachments: ["note", { link: ["url"] }] },
  ],
});

if (readonlyUnionMembers.success && mutableUnionMembers.success) {
  const _same: Equal<
    typeof readonlyUnionMembers.data,
    typeof mutableUnionMembers.data
  > = true;
}

// The Infer…Result and …Config types take readonly selections.
type ReadonlyListTodos = InferListTodosResult<typeof COMMENT_FIELDS>;
type MutableListTodos = InferListTodosResult<
  ["id", { user: ["id", "name"] }]
>;
const _inferListTodos: Equal<ReadonlyListTodos, MutableListTodos> = true;

export const readonlyConfig: ListTodosConfig = { fields: COMMENT_FIELDS };

// Channel functions take them as their HTTP counterparts do.
declare const mockChannel: Channel;

export const mutableUserTodos = await listTodos({
  fields: ["id", { user: ["id", "name"] }],
});
type MutableUserTodos = Extract<
  typeof mutableUserTodos,
  { success: true }
>["data"];

listTodosChannel({
  channel: mockChannel,
  fields: ["id", { user: USER_FIELDS }],
  resultHandler: (result) => {
    if (result.success) {
      const _same: Equal<typeof result.data, MutableUserTodos> = true;
    }
  },
});

// Empty selections infer what `fields: []` infers: records without fields
// (`fields: []` infers never[], which is an empty selection too). This checks
// the types only: the server rejects an empty top-level list with
// `empty_fields_array`.
const EMPTY_FIELDS = [] as const;

export const readonlyEmpty = await listTodos({ fields: EMPTY_FIELDS });
export const mutableEmpty = await listTodos({ fields: [] });

if (readonlyEmpty.success && mutableEmpty.success) {
  const _same: Equal<typeof readonlyEmpty.data, typeof mutableEmpty.data> =
    true;
  const _empty: Equal<typeof mutableEmpty.data, {}[]> = true;
}

export const readonlyEmptyQuote = await quotePrice({
  fields: EMPTY_FIELDS,
});
export const mutableEmptyQuote = await quotePrice({
  fields: [],
});

if (readonlyEmptyQuote.success && mutableEmptyQuote.success) {
  const _same: Equal<
    typeof readonlyEmptyQuote.data,
    typeof mutableEmptyQuote.data
  > = true;
}
