// SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs.contributors>
//
// SPDX-License-Identifier: MIT

// Readonly field selections - shouldFail
//
// A readonly selection is checked like a mutable one.

import { listSubfieldItems, listTodos } from "../generated";

const UNKNOWN_FIELD = ["id", "nope"] as const;

export const unknownField = await listTodos({
  // @ts-expect-error - "nope" is not a field of Todo
  fields: UNKNOWN_FIELD,
});

const UNKNOWN_SUBFIELD = ["id", { price: ["currency", "nope"] }] as const;

export const unknownSubfield = await listSubfieldItems({
  // @ts-expect-error - "nope" is not a declared sub-field of Money
  fields: UNKNOWN_SUBFIELD,
});

const UNKNOWN_UNION_SUBFIELD = [{ choice: [{ money: ["nope"] }] }] as const;

export const unknownUnionSubfield = await listSubfieldItems({
  // @ts-expect-error - "nope" is not a declared sub-field of the money member
  fields: UNKNOWN_UNION_SUBFIELD,
});

const UNKNOWN_TYPED_MAP_SUBFIELD = [{ details: [{ price: ["nope"] }] }] as const;

export const unknownTypedMapSubfield = await listSubfieldItems({
  // @ts-expect-error - "nope" is not a declared sub-field of details.price
  fields: UNKNOWN_TYPED_MAP_SUBFIELD,
});

const NESTED_ON_SCALAR = ["id", { title: ["length"] }] as const;

export const nestedOnScalar = await listTodos({
  // @ts-expect-error - title is a string, which takes no field list
  fields: NESTED_ON_SCALAR,
});

const UNKNOWN_NESTED_FIELD = ["id", "nope"] as const;

export const unknownNestedField = await listTodos({
  fields: [
    {
      // @ts-expect-error - "nope" is not a field of User
      user: UNKNOWN_NESTED_FIELD,
    },
  ],
});
