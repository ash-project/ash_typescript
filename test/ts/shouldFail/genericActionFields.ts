// SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs.contributors>
//
// SPDX-License-Identifier: MIT

// A generic action whose result is field-selectable requires `fields`: the
// runtime answers `missing_required_parameter` without it.

import { processDataInputParsing } from "../generated";
import type { ProcessDataInputParsingInput } from "../generated";

declare const input: ProcessDataInputParsingInput;

// @ts-expect-error - fields can't be undefined
processDataInputParsing({ input, fields: undefined });

// @ts-expect-error - fields is required
processDataInputParsing({ input });
