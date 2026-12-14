// SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs.contributors>
//
// SPDX-License-Identifier: MIT

// TypeScript test file for validating INCORRECT usage patterns
// This file should FAIL to compile and demonstrates invalid usage that should be caught by TypeScript
//
// This is the entry point that imports all feature-specific failure test files

// Import all shouldFail feature tests
import "./shouldFail/invalidFields";
import "./shouldFail/invalidCalcArgs";
import "./shouldFail/invalidStructure";
import "./shouldFail/typeMismatches";
import "./shouldFail/unionValidation";
import "./shouldFail/customFetchErrors";
import "./shouldFail/invalidChannelUsage";
import "./shouldFail/operations";
import "./shouldFail/wrongPaginationTypes";
import "./shouldFail/requiredPagination";
import "./shouldFail/pageFalse";
import "./shouldFail/noFieldsReadActions";
import "./shouldFail/genericActionFields";
import "./shouldFail/loadRestrictions";
import "./shouldFail/embeddedLoadRestrictions";
import "./shouldFail/unionLoadRestrictions";
import "./shouldFail/restrictedSchemaAgreement";
import "./shouldFail/firstAggregates";
import "./shouldFail/invalidTypedChannelUsage";
import "./shouldFail/nonFieldCalculations";
import "./shouldFail/invalidSort";
import "./shouldFail/nestedQueryOpts";
import "./shouldFail/disabledQueryOptions";
import "./shouldFail/typedControllerResults";
import "./shouldFail/getByMappedField";
import "./shouldFail/validationGetBy";
import "./shouldFail/arrayUnionHas";
import "./shouldFail/unexposedRelationships";
import "./shouldFail/customTypes";
import "./shouldFail/typeAliases";
import "./shouldFail/schemaAliases";
import "./shouldFail/structuredFilters";
import "./shouldFail/errorPath";
import "./shouldFail/readonlySelections";

// Import Zod schema validation failure tests
import "./zod/shouldFail/invalidZodUsage";
import "./zod/shouldFail/complexInvalidSchemas";
import "./zod/shouldFail/constraintValidation";

// Import Valibot schema validation failure tests
import "./valibot/shouldFail/constraintValidation";

console.log("This file should NOT compile due to TypeScript errors!");
