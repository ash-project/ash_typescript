// SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs.contributors>
//
// SPDX-License-Identifier: MIT

// TypeScript test file for validating correct usage of generated types
// This file should compile without errors and demonstrates valid usage patterns
//
// This is the entry point that imports all feature-specific test files

// Import all shouldPass feature tests
import "./shouldPass/customTypes";
import "./shouldPass/typeAliases";
import "./shouldPass/schemaAliases";
import "./shouldPass/calculations";
import "./shouldPass/relationships";
import "./shouldPass/operations";
import "./shouldPass/embeddedResources";
import "./shouldPass/unionTypes";
import "./shouldPass/typedMaps";
import "./shouldPass/complexScenarios";
import "./shouldPass/typedStructs";
import "./shouldPass/keywordTuple";
import "./shouldPass/customFetch";
import "./shouldPass/fetchOptionsAdvanced";
import "./shouldPass/channelOperations";
import "./shouldPass/channelValidations";
import "./shouldPass/channelTimeoutTest";
import "./shouldPass/channelLifecycleHooks";
import "./shouldPass/untypedMaps";
import "./shouldPass/conditionalPagination";
import "./shouldPass/precisePaginationTypes";
import "./shouldPass/typedQueryPages";
import "./shouldPass/zodParsedInput";
import "./shouldPass/requiredPagination";
import "./shouldPass/pageFalse";
import "./shouldPass/errorFields";
import "./shouldPass/typedControllerResults";
import "./shouldPass/metadata";
import "./shouldPass/paginatedMetadata";
import "./shouldPass/noArgCalculations";
import "./shouldPass/genericActionTypedStruct";
import "./shouldPass/rpcLifecycleHooks";
import "./shouldPass/noFields";
import "./shouldPass/noFieldsTypeInference";
import "./shouldPass/channelNoFieldsTypeInference";
import "./shouldPass/unionCalculationSyntax";
import "./shouldPass/argsWithFieldConstraints";
import "./shouldPass/inputOptionality";
import "./shouldPass/get";
import "./shouldPass/getBy";
import "./shouldPass/validationGetBy";
import "./shouldPass/structArguments";
import "./shouldPass/identities";
import "./shouldPass/compositePrimaryKey";
import "./shouldPass/loadRestrictions";
import "./shouldPass/embeddedLoadRestrictions";
import "./shouldPass/unionLoadRestrictions";
import "./shouldPass/restrictedSchemaAgreement";
import "./shouldPass/firstAggregates";
import "./shouldPass/typedChannelOperations";
import "./shouldPass/sortFields";
import "./shouldPass/nestedQueryOpts";
import "./shouldPass/hoistedSatisfiesFields";
import "./shouldPass/readonlySelections";
import "./shouldPass/structuredFilters";
import "./shouldPass/typedQueryEnvelopes";
import "./rpcHooks";

// Import Zod schema validation tests
import "./zod/shouldPass/basicZodUsage";
import "./zod/shouldPass/complexSchemaValidation";
import "./zod/shouldPass/constraintValidation";

// Import Valibot schema validation tests
import "./valibot/shouldPass/constraintValidation";

console.log("All shouldPass tests should compile successfully!");
