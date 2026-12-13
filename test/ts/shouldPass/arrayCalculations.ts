// SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs.contributors>
//
// SPDX-License-Identifier: MIT

// Calculations with arguments that return arrays - shouldPass
// A selection takes `args` and `fields`, and the result is an array of the
// selected fields.

import {
  getTodo,
  listTodosArrayCalculations,
  type ListTodosArrayCalculationsResult,
} from "../generated";

// Each type is assignable to the other. The inferred fields are an
// intersection of one object type per selected field.
type Equal<A, B> = [A] extends [B] ? ([B] extends [A] ? true : false) : false;
const assertType = <_T extends true>() => {};

// An array of typed maps
export const scoredTags = await getTodo({
  input: { id: "00000000-0000-0000-0000-000000000001" },
  fields: [
    "id",
    { scoredTags: { args: { multiplier: 2 }, fields: ["tag", "score"] } },
  ],
});

if (scoredTags.success && scoredTags.data) {
  type ScoredTags = typeof scoredTags.data.scoredTags;
  assertType<Equal<ScoredTags, Array<{ tag: string; score: number }>>>();
  assertType<Equal<keyof ScoredTags[number], "tag" | "score">>();

  const firstTag: string | undefined = scoredTags.data.scoredTags[0]?.tag;
}

// Only the selected fields of the typed maps
export const scoredTagNames = await getTodo({
  input: { id: "00000000-0000-0000-0000-000000000001" },
  fields: [{ scoredTags: { args: { multiplier: 1 }, fields: ["tag"] } }],
});

if (scoredTagNames.success && scoredTagNames.data) {
  type ScoredTagNames = typeof scoredTagNames.data.scoredTags;
  assertType<Equal<ScoredTagNames, Array<{ tag: string }>>>();
  assertType<Equal<keyof ScoredTagNames[number], "tag">>();
}

// A nilable array of embedded resources
export const metadataEntries = await getTodo({
  input: { id: "00000000-0000-0000-0000-000000000001" },
  fields: [
    {
      metadataEntries: {
        args: { category: "work" },
        fields: ["id", "category", "priorityScore"],
      },
    },
  ],
});

if (metadataEntries.success && metadataEntries.data) {
  type MetadataEntries = typeof metadataEntries.data.metadataEntries;
  type Entry = NonNullable<MetadataEntries>[number];

  assertType<Equal<null extends MetadataEntries ? true : false, true>>();
  assertType<Equal<Entry["category"], string>>();
  assertType<Equal<keyof Entry, "id" | "category" | "priorityScore">>();
}

// A typed query that selects both
type ArrayCalculationsRow = ListTodosArrayCalculationsResult[number];

assertType<
  Equal<ArrayCalculationsRow["scoredTags"], Array<{ tag: string; score: number }>>
>();

export const arrayCalculationsFields = listTodosArrayCalculations;
