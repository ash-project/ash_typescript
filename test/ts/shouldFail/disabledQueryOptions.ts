// SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
//
// SPDX-License-Identifier: MIT

// Disabled query options - shouldFail
// A top-level sort or filter on an action with enable_sort?: false or
// enable_filter?: false is rejected by the types (and by the runtime).

import {
  listTodosNoFilter,
  listTodosNoFilterNoSort,
  listTodosNoSort,
} from "../generated";

// Test 1: sort on an enable_sort?: false action
export const sortDisabled = await listTodosNoSort({
  fields: ["id", "title"],
  // @ts-expect-error - sort is never for enable_sort?: false
  sort: "-title",
});

// Test 2: filter on an enable_filter?: false action
export const filterDisabled = await listTodosNoFilter({
  fields: ["id", "title"],
  // @ts-expect-error - filter is never for enable_filter?: false
  filter: { title: { eq: "x" } },
});

// Test 3: sort on an action with both disabled
export const sortBothDisabled = await listTodosNoFilterNoSort({
  fields: ["id"],
  // @ts-expect-error - sort is never when sorting is disabled
  sort: "-title",
});

// Test 4: filter on an action with both disabled
export const filterBothDisabled = await listTodosNoFilterNoSort({
  fields: ["id"],
  // @ts-expect-error - filter is never when filtering is disabled
  filter: { title: { eq: "x" } },
});

// These should succeed: the option that stays enabled, and pagination.
export const filterWithSortDisabled = await listTodosNoSort({
  fields: ["id", "title"],
  filter: { title: { eq: "x" } },
  page: { limit: 20 },
});

export const sortWithFilterDisabled = await listTodosNoFilter({
  fields: ["id", "title"],
  sort: "-title",
  page: { limit: 20 },
});
