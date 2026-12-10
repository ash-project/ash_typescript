// SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs.contributors>
//
// SPDX-License-Identifier: MIT

// AshRpcError.path - shouldFail
// The runtime sends array indexes in an error path as numbers, so the path
// isn't a string[].

import type { AshRpcError } from "../generated";

export function pathAsStrings(error: AshRpcError) {
  // @ts-expect-error - path holds array indexes as numbers
  const path: string[] = error.path;
  return path;
}
