// SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs.contributors>
//
// SPDX-License-Identifier: MIT

// Runtime test runner for Valibot constraint validation
// This script executes the constraint validation tests and verifies they work at runtime

import * as shouldPass from "./valibot/shouldPass/constraintValidation";
import * as shouldFail from "./valibot/shouldFail/constraintValidation";
import * as customPass from "./valibot/shouldPass/customTypeSchemas";
import * as customFail from "./valibot/shouldFail/customTypeSchemas";
import * as routePass from "./valibot/shouldPass/routeSchemas";
import * as routeFail from "./valibot/shouldFail/routeSchemas";
import * as recursivePass from "./valibot/shouldPass/recursiveSchemas";
import * as recursiveFail from "./valibot/shouldFail/recursiveSchemas";
import * as stringTypeValues from "./valibot/shouldPass/stringTypeValues";

interface TestResult {
  name: string;
  passed: boolean;
  error?: string;
}

const results: TestResult[] = [];

function runTest(name: string, fn: () => any): void {
  try {
    fn();
    results.push({ name, passed: true });
    console.log(`✓ ${name}`);
  } catch (error) {
    results.push({
      name,
      passed: false,
      error: error instanceof Error ? error.message : String(error)
    });
    console.error(`✗ ${name}: ${error instanceof Error ? error.message : error}`);
  }
}

console.log("\n========================================");
console.log("Running Valibot Constraint Validation Tests");
console.log("========================================\n");

console.log("--- Tests that SHOULD PASS (valid constraints) ---\n");

runTest("testIntegerMinConstraint", () => shouldPass.testIntegerMinConstraint());
runTest("testIntegerMaxConstraint", () => shouldPass.testIntegerMaxConstraint());
runTest("testIntegerMidRangeConstraint", () => shouldPass.testIntegerMidRangeConstraint());
runTest("testStringMinLengthConstraint", () => shouldPass.testStringMinLengthConstraint());
runTest("testStringMaxLengthConstraint", () => shouldPass.testStringMaxLengthConstraint());
runTest("testStringMidRangeLengthConstraint", () => shouldPass.testStringMidRangeLengthConstraint());
runTest("testRegexConstraintValid", () => shouldPass.testRegexConstraintValid());
runTest("testRegexConstraintHttpUrl", () => shouldPass.testRegexConstraintHttpUrl());
runTest("testAllConstraintsTogether", () => shouldPass.testAllConstraintsTogether());
runTest("testSafeParsingWithConstraints", () => shouldPass.testSafeParsingWithConstraints());
runTest("testOptionalConstrainedField", () => shouldPass.testOptionalConstrainedField());
runTest("testValidEmails", () => shouldPass.testValidEmails());
runTest("testValidPhoneNumbers", () => shouldPass.testValidPhoneNumbers());
runTest("testValidHexColors", () => shouldPass.testValidHexColors());
runTest("testValidSlugs", () => shouldPass.testValidSlugs());
runTest("testValidVersions", () => shouldPass.testValidVersions());
runTest("testCaseInsensitiveCodes", () => shouldPass.testCaseInsensitiveCodes());
runTest("testOptionalUrlOmitted", () => shouldPass.testOptionalUrlOmitted());
runTest("testOptionalUrlProvided", () => shouldPass.testOptionalUrlProvided());
runTest("testFloatPriceValid", () => shouldPass.testFloatPriceValid());
runTest("testFloatTemperatureValid", () => shouldPass.testFloatTemperatureValid());
runTest("testFloatPercentageValid", () => shouldPass.testFloatPercentageValid());
runTest("testOptionalFloatOmitted", () => shouldPass.testOptionalFloatOmitted());
runTest("testOptionalFloatProvided", () => shouldPass.testOptionalFloatProvided());
runTest("testFloatPrecision", () => shouldPass.testFloatPrecision());
runTest("testCiStringUsernameValid", () => shouldPass.testCiStringUsernameValid());
runTest("testCiStringCompanyNameValid", () => shouldPass.testCiStringCompanyNameValid());
runTest("testCiStringCountryCodeValid", () => shouldPass.testCiStringCountryCodeValid());
runTest("testOptionalCiStringOmitted", () => shouldPass.testOptionalCiStringOmitted());
runTest("testOptionalCiStringProvided", () => shouldPass.testOptionalCiStringProvided());
runTest("testCiStringCaseVariations", () => shouldPass.testCiStringCaseVariations());
runTest("testMoneyValidShape", () => shouldPass.testMoneyValidShape());
runTest("testMoneyOptionalOmitted", () => shouldPass.testMoneyOptionalOmitted());
runTest("testNullableDescriptionAcceptsNull", () => shouldPass.testNullableDescriptionAcceptsNull());
runTest("testNullableOptionalUrlAcceptsNull", () => shouldPass.testNullableOptionalUrlAcceptsNull());
runTest("testNullableOptionalRatingAcceptsNull", () => shouldPass.testNullableOptionalRatingAcceptsNull());
runTest("testNullableOptionalNicknameAcceptsNull", () => shouldPass.testNullableOptionalNicknameAcceptsNull());
runTest("testNullableMoneyAcceptsNull", () => shouldPass.testNullableMoneyAcceptsNull());
runTest("testNullableTypedStructAcceptsNull", () => shouldPass.testNullableTypedStructAcceptsNull());
runTest("testUpdateTaskAllOmittable", () => shouldPass.testUpdateTaskAllOmittable());
runTest("testUpdateTaskOmittableTitleAcceptsValue", () => shouldPass.testUpdateTaskOmittableTitleAcceptsValue());
runTest("testUpdateTaskOmittableArchivedAcceptsValue", () => shouldPass.testUpdateTaskOmittableArchivedAcceptsValue());
runTest("testEmptyOkStringAcceptsEmpty", () => shouldPass.testEmptyOkStringAcceptsEmpty());
runTest("testArrayCardinalityBoundaries", () => shouldPass.testArrayCardinalityBoundaries());
runTest("testOptionalArrayOmitted", () => shouldPass.testOptionalArrayOmitted());
runTest("testNullableArrayAcceptsNull", () => shouldPass.testNullableArrayAcceptsNull());

console.log("\n--- Tests that SHOULD FAIL (invalid constraints) ---\n");

runTest("testIntegerBelowMin", () => shouldFail.testIntegerBelowMin());
runTest("testIntegerAboveMax", () => shouldFail.testIntegerAboveMax());
runTest("testIntegerNegative", () => shouldFail.testIntegerNegative());
runTest("testStringEmpty", () => shouldFail.testStringEmpty());
runTest("testStringTooLong", () => shouldFail.testStringTooLong());
runTest("testStringWayTooLong", () => shouldFail.testStringWayTooLong());
runTest("testRegexInvalidUrl", () => shouldFail.testRegexInvalidUrl());
runTest("testRegexFtpUrl", () => shouldFail.testRegexFtpUrl());
runTest("testMultipleConstraintViolations", () => shouldFail.testMultipleConstraintViolations());
runTest("testSafeParseConstraintViolation", () => shouldFail.testSafeParseConstraintViolation());
runTest("testIntegerFloatingPoint", () => shouldFail.testIntegerFloatingPoint());
runTest("testBoundaryViolations", () => shouldFail.testBoundaryViolations());
runTest("testRequiredFieldMissing", () => shouldFail.testRequiredFieldMissing());
runTest("testInvalidEmailNoAt", () => shouldFail.testInvalidEmailNoAt());
runTest("testInvalidEmailNoDomain", () => shouldFail.testInvalidEmailNoDomain());
runTest("testInvalidPhoneStartsWithZero", () => shouldFail.testInvalidPhoneStartsWithZero());
runTest("testInvalidPhoneTooShort", () => shouldFail.testInvalidPhoneTooShort());
runTest("testInvalidHexColorLength", () => shouldFail.testInvalidHexColorLength());
runTest("testInvalidHexColorNoHash", () => shouldFail.testInvalidHexColorNoHash());
runTest("testInvalidSlugUppercase", () => shouldFail.testInvalidSlugUppercase());
runTest("testInvalidSlugStartsWithHyphen", () => shouldFail.testInvalidSlugStartsWithHyphen());
runTest("testInvalidVersionMissingPatch", () => shouldFail.testInvalidVersionMissingPatch());
runTest("testInvalidVersionWithLetters", () => shouldFail.testInvalidVersionWithLetters());
runTest("testInvalidCodeWrongFormat", () => shouldFail.testInvalidCodeWrongFormat());
runTest("testInvalidOptionalUrlWrongProtocol", () => shouldFail.testInvalidOptionalUrlWrongProtocol());
runTest("testFloatPriceBelowMin", () => shouldFail.testFloatPriceBelowMin());
runTest("testFloatPriceAboveMax", () => shouldFail.testFloatPriceAboveMax());
runTest("testFloatTemperatureAtGtBoundary", () => shouldFail.testFloatTemperatureAtGtBoundary());
runTest("testFloatTemperatureAtLtBoundary", () => shouldFail.testFloatTemperatureAtLtBoundary());
runTest("testFloatPercentageBelowMin", () => shouldFail.testFloatPercentageBelowMin());
runTest("testFloatPercentageAboveMax", () => shouldFail.testFloatPercentageAboveMax());
runTest("testOptionalFloatInvalid", () => shouldFail.testOptionalFloatInvalid());
runTest("testMultipleFloatViolations", () => shouldFail.testMultipleFloatViolations());
runTest("testCiStringUsernameTooShort", () => shouldFail.testCiStringUsernameTooShort());
runTest("testCiStringUsernameTooLong", () => shouldFail.testCiStringUsernameTooLong());
runTest("testCiStringCompanyNameInvalidChars", () => shouldFail.testCiStringCompanyNameInvalidChars());
runTest("testCiStringCompanyNameTooShort", () => shouldFail.testCiStringCompanyNameTooShort());
runTest("testCiStringCountryCodeWrongLength", () => shouldFail.testCiStringCountryCodeWrongLength());
runTest("testCiStringCountryCodeWithNumber", () => shouldFail.testCiStringCountryCodeWithNumber());
runTest("testOptionalCiStringInvalid", () => shouldFail.testOptionalCiStringInvalid());
runTest("testMultipleCiStringViolations", () => shouldFail.testMultipleCiStringViolations());
runTest("testMoneyMissingAmount", () => shouldFail.testMoneyMissingAmount());
runTest("testMoneyWrongFieldTypes", () => shouldFail.testMoneyWrongFieldTypes());
runTest("testOmittableOnlyTitleRejectsNull", () => shouldFail.testOmittableOnlyTitleRejectsNull());
runTest("testOmittableOnlyArchivedRejectsNull", () => shouldFail.testOmittableOnlyArchivedRejectsNull());
runTest("testRequiredTitleRejectsNullOnCreate", () => shouldFail.testRequiredTitleRejectsNullOnCreate());
runTest("testNullableStringRejectsEmpty", () => shouldFail.testNullableStringRejectsEmpty());
runTest("testArrayBelowMinimum", () => shouldFail.testArrayBelowMinimum());
runTest("testArrayAboveMaximum", () => shouldFail.testArrayAboveMaximum());
runTest("testArrayItemConstraintViolation", () => shouldFail.testArrayItemConstraintViolation());
runTest("testOptionalArrayRejectsNull", () => shouldFail.testOptionalArrayRejectsNull());

console.log("\n--- Custom types and custom_types entry schemas ---\n");

runTest("testColorPaletteObjectAccepted", () => customPass.testColorPaletteObjectAccepted());
runTest("testPriorityScoreNumberAccepted", () => customPass.testPriorityScoreNumberAccepted());
runTest("testOverriddenCustomIdAccepted", () => customPass.testOverriddenCustomIdAccepted());
runTest("testOverriddenGeoPointAccepted", () => customPass.testOverriddenGeoPointAccepted());
runTest("testPriorityScoreStringRejected", () => customFail.testPriorityScoreStringRejected());
runTest("testOverriddenCustomIdTooShort", () => customFail.testOverriddenCustomIdTooShort());
runTest("testOverriddenGeoPointOutOfRange", () => customFail.testOverriddenGeoPointOutOfRange());
runTest("testOverriddenGeoPointMissingField", () => customFail.testOverriddenGeoPointMissingField());
runTest("testMoneyValibotSchemaAccepted", () => customPass.testMoneyValibotSchemaAccepted());
runTest("testLineItemValibotSchemaAccepted", () => customPass.testLineItemValibotSchemaAccepted());
runTest("testMoneyValibotSchemaRejectsMissingAmount", () => customFail.testMoneyValibotSchemaRejectsMissingAmount());
runTest("testLineItemValibotSchemaRejectsBadMeta", () => customFail.testLineItemValibotSchemaRejectsBadMeta());
runTest("testCompositePointValibotSchemaAccepted", () => customPass.testCompositePointValibotSchemaAccepted());
runTest("testCompositePointValibotSchemaRejectsMissingEntry", () => customFail.testCompositePointValibotSchemaRejectsMissingEntry());
runTest("testCompositePointValibotSchemaRejectsFloat", () => customFail.testCompositePointValibotSchemaRejectsFloat());

console.log("\n--- Route schemas and the Theme schema ---\n");

runTest("testLoginRouteSchemaAccepted", () => routePass.testLoginRouteSchemaAccepted());
runTest("testCreateTaskRouteSchemaAccepted", () => routePass.testCreateTaskRouteSchemaAccepted());
runTest("testThemeSchemaAccepted", () => routePass.testThemeSchemaAccepted());
runTest("testLoginRouteSchemaRejectsMissingCode", () => routeFail.testLoginRouteSchemaRejectsMissingCode());
runTest("testCreateTaskRouteSchemaRejectsMissingTitle", () => routeFail.testCreateTaskRouteSchemaRejectsMissingTitle());
runTest("testThemeSchemaRejectsNonHexColor", () => routeFail.testThemeSchemaRejectsNonHexColor());
runTest("testThemeSchemaRejectsCodeWithoutPrefix", () => routeFail.testThemeSchemaRejectsCodeWithoutPrefix());

console.log("\n--- Recursive embedded resource schemas ---\n");

runTest("testRecursiveNoteAccepted", () => recursivePass.testRecursiveNoteAccepted());
runTest("testMutuallyRecursiveOutlineAccepted", () => recursivePass.testMutuallyRecursiveOutlineAccepted());
runTest("testActionSchemaWithRecursiveArgumentsAccepted", () => recursivePass.testActionSchemaWithRecursiveArgumentsAccepted());
runTest("testRecursiveNoteRejectsInvalidNestedReply", () => recursiveFail.testRecursiveNoteRejectsInvalidNestedReply());
runTest("testMutuallyRecursiveOutlineRejectsInvalidNestedItem", () => recursiveFail.testMutuallyRecursiveOutlineRejectsInvalidNestedItem());
runTest("testActionSchemaRejectsInvalidPinnedReply", () => recursiveFail.testActionSchemaRejectsInvalidPinnedReply());

runTest("testStringTypeValuesMatchAsh", () => stringTypeValues.testStringTypeValuesMatchAsh());

console.log("\n========================================");
console.log("Test Results Summary");
console.log("========================================\n");

const passed = results.filter(r => r.passed).length;
const failed = results.filter(r => !r.passed).length;
const total = results.length;

console.log(`Total: ${total}`);
console.log(`Passed: ${passed} ✓`);
console.log(`Failed: ${failed} ✗`);

if (failed > 0) {
  console.log("\nFailed tests:");
  results
    .filter(r => !r.passed)
    .forEach(r => {
      console.log(`  - ${r.name}: ${r.error}`);
    });
  throw new Error(`${failed} test(s) failed`);
} else {
  console.log("\n✓ All Valibot constraint validation tests passed!");
}
