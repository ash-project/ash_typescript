// SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs.contributors>
//
// SPDX-License-Identifier: MIT

// Runtime tests for the generated HTTP request helpers: which responses are
// returned as they are, and which become a `network_error`, for actions and
// validations, and what the afterRequest hooks get (see rpcHooks.ts).

import { listTodos, validateCreateTodo } from "./generated";

let failures = 0;

async function runTest(name: string, fn: () => Promise<void>) {
  try {
    await fn();
    console.log(`✓ ${name}`);
  } catch (error) {
    failures++;
    console.error(`✗ ${name}: ${error instanceof Error ? error.message : error}`);
  }
}

function assertEqual(actual: unknown, expected: unknown, what: string) {
  const a = JSON.stringify(actual);
  const e = JSON.stringify(expected);
  if (a !== e) throw new Error(`${what}: expected ${e}, got ${a}`);
}

const respond =
  (status: number, body: string, statusText = "") =>
  async () =>
    new Response(body, { status, statusText });

async function runAction(customFetch: () => Promise<Response>) {
  const hookResults: Array<{ result: any; body: string }> = [];
  const result = await listTodos({ fields: ["id"], customFetch, hookCtx: { hookResults } });
  return { result, hookResults };
}

async function runValidation(customFetch: () => Promise<Response>) {
  const hookResults: any[] = [];
  const result = await validateCreateTodo({
    input: { title: "Valid", userId: "123e4567-e89b-12d3-a456-426614174000" },
    customFetch,
    hookCtx: { hookResults },
  });
  return { result, hookResults };
}

const crash = {
  success: false,
  errors: [
    {
      type: "internal_error",
      message: "Something went wrong. Error ID: %{errorId}",
      shortMessage: "Internal error",
      vars: { errorId: "a1b2" },
      fields: [],
      path: [],
      details: {},
    },
  ],
};

const networkError = (status: number, statusText: string) => ({
  success: false,
  errors: [
    {
      type: "network_error",
      message: `Network request failed: ${statusText}`,
      shortMessage: "Network error",
      vars: { statusCode: status, statusText },
      fields: [],
      path: [],
      details: { statusCode: status },
    },
  ],
});

// Bodies of a non-2xx response that are no RPC failure.
const otherBodies: Array<[string, string]> = [
  ["an HTML page", "<html>Bad Gateway</html>"],
  ["an empty body", ""],
  ["other JSON", JSON.stringify({ errors: { detail: "Bad Gateway" } })],
  ["JSON null", "null"],
  ["a success", JSON.stringify({ success: true, data: [] })],
  ["a failure without errors", JSON.stringify({ success: false })],
  ["a failure whose errors aren't a list", JSON.stringify({ success: false, errors: {} })],
];

async function main() {
  await runTest("an action's 200 is returned, success or failure", async () => {
    const success = { success: true, data: [{ id: "1" }] };
    const ok = await runAction(respond(200, JSON.stringify(success)));
    assertEqual(ok.result, success, "success");
    assertEqual(ok.hookResults, [{ result: success, body: "" }], "hook result");

    const failed = await runAction(respond(200, JSON.stringify(crash)));
    assertEqual(failed.result, crash, "failure");
  });

  await runTest("an action returns the RPC failure of a 500, and its hook gets it", async () => {
    const body = JSON.stringify(crash);
    const { result, hookResults } = await runAction(respond(500, body, "Internal Server Error"));
    assertEqual(result, crash, "result");
    // The hook could still read the body from the response.
    assertEqual(hookResults, [{ result: crash, body }], "hook result");
  });

  await runTest("a validation returns the RPC failure of a 500, and its hook gets it", async () => {
    const { result, hookResults } = await runValidation(respond(500, JSON.stringify(crash)));
    assertEqual(result, crash, "result");
    assertEqual(hookResults, [crash], "hook result");
  });

  await runTest("any other non-2xx status with an RPC failure returns it too", async () => {
    const { result } = await runAction(respond(404, JSON.stringify(crash)));
    assertEqual(result, crash, "result");
  });

  for (const [name, body] of otherBodies) {
    await runTest(`a non-2xx response with ${name} is a network_error`, async () => {
      const action = await runAction(respond(502, body, "Bad Gateway"));
      assertEqual(action.result, networkError(502, "Bad Gateway"), "action result");
      assertEqual(action.hookResults, [{ result: null, body }], "action hook result");

      const validation = await runValidation(respond(502, body, "Bad Gateway"));
      assertEqual(validation.result, networkError(502, "Bad Gateway"), "validation result");
      assertEqual(validation.hookResults, [null], "validation hook result");
    });
  }

  await runTest("a non-2xx response whose body can't be read is a network_error", async () => {
    const { result } = await runAction(async () => {
      const response = new Response("gone", { status: 502, statusText: "Bad Gateway" });
      await response.text();
      // The test hook reads the body of a non-2xx response: give it one.
      response.text = async () => "";
      return response;
    });
    assertEqual(result, networkError(502, "Bad Gateway"), "result");
  });

  if (failures > 0) {
    // An unhandled rejection exits node with a non-zero status
    throw new Error(`${failures} RPC request test(s) failed`);
  }
  console.log("\nAll RPC request tests passed");
}

main();
