// SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs.contributors>
//
// SPDX-License-Identifier: MIT

// `page: false` - shouldPass
// On a list read whose pagination isn't required, `page: false` turns
// pagination off: the result is always a plain array.

import {
  listRecentTodos,
  listTodos,
  listTodosChannel,
  searchPaginatedTodos,
} from "../generated";
import { Channel } from "phoenix";

// Offset and keyset, optional
export const mixedPageFalse = await listTodos({
  fields: ["id", "title"],
  page: false,
});

if (mixedPageFalse.success) {
  const todos: Array<{ id: string; title: string }> = mixedPageFalse.data;
  // @ts-expect-error - a plain array, not a page
  const hasMore = mixedPageFalse.data.hasMore;
}

// Keyset only, optional
export const keysetPageFalse = await listRecentTodos({
  fields: ["id"],
  page: false,
});

if (keysetPageFalse.success) {
  const ids: Array<{ id: string }> = keysetPageFalse.data;
}

// Offset only, required: needs a page object
export const offsetRequiredWithPage = await searchPaginatedTodos({
  input: { query: "x" },
  fields: ["id"],
  page: { limit: 5 },
});

// Channel functions take it too
declare const channel: Channel;

listTodosChannel({
  channel,
  fields: ["id"],
  page: false,
  resultHandler: (result) => {
    if (result.success) {
      const todos: Array<{ id: string }> = result.data;
    }
  },
});
