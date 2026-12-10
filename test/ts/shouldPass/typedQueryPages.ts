// SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs.contributors>
//
// SPDX-License-Identifier: MIT

// Typed queries over paginated reads: a read that requires pagination returns
// a page; an optional one returns records, and its page type is exported too.

import type {
  MixedRequiredTodosResult,
  ListTodosUserPageResult,
  ListTodosUserPagePageResult,
} from "../generated";

declare const requiredPage: MixedRequiredTodosResult;
export const requiredTitles: string[] = requiredPage.results.map((t) => t.title);
export const requiredHasMore: boolean = requiredPage.hasMore;

declare const records: ListTodosUserPageResult;
export const recordTitles: string[] = records.map((t) => t.title);

declare const optionalPage: ListTodosUserPagePageResult;
export const optionalTitles: string[] = optionalPage.results.map((t) => t.title);
