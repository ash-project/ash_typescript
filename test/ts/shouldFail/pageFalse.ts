// SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs.contributors>
//
// SPDX-License-Identifier: MIT

// `page: false` - shouldFail
// Only list reads whose pagination isn't required take `page: false`.

import {
  createTodo,
  getTodo,
  listHighPriorityTodos,
  listKeysetRequiredTodos,
  listMixedRequiredTodos,
  listTodos,
  searchPaginatedTodos,
} from "../generated";

export const requiredOffset = await searchPaginatedTodos({
  input: { query: "x" },
  fields: ["id"],
  // @ts-expect-error - pagination is required
  page: false,
});

export const requiredKeyset = await listKeysetRequiredTodos({
  fields: ["id"],
  // @ts-expect-error - pagination is required
  page: false,
});

export const requiredMixed = await listMixedRequiredTodos({
  fields: ["id"],
  // @ts-expect-error - pagination is required
  page: false,
});

export const unpaginatedRead = await listHighPriorityTodos({
  fields: ["id"],
  // @ts-expect-error - a read without pagination takes no page
  page: false,
});

export const getRead = await getTodo({
  fields: ["id"],
  input: { id: "00000000-0000-0000-0000-000000000000" },
  // @ts-expect-error - a get read takes no page
  page: false,
});

export const mutation = await createTodo({
  fields: ["id"],
  input: { title: "t", userId: "00000000-0000-0000-0000-000000000000" },
  // @ts-expect-error - a mutation takes no page
  page: false,
});

export const pageFalseIsNotAPage = await listTodos({
  fields: ["id"],
  page: false,
});

if (pageFalseIsNotAPage.success) {
  // @ts-expect-error - `page: false` gives a plain array
  const results = pageFalseIsNotAPage.data.results;
}

export const pageTrue = await listTodos({
  fields: ["id"],
  // @ts-expect-error - only `false` turns pagination off
  page: true,
});
