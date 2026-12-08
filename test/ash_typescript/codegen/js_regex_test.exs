# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Codegen.JsRegexTest do
  @moduledoc """
  `SchemaCore.js_regex/1` translates a `match` constraint to a JavaScript regex
  literal only where the two mean the same: the `i`, `m` and `s` options, `\\A`
  and `\\z` (as `^` and `$`, without `m`), escapes JavaScript reads the same way,
  and unescaped `/` escaped. Anything else (`x`, `u`, `U`, `\\Z`, `\\h`, …) is
  skipped with a reason, and the schemas leave the check to the server.
  """
  use ExUnit.Case, async: true

  alias AshTypescript.Codegen.SchemaCore
  alias AshTypescript.Codegen.ValibotSchemaGenerator
  alias AshTypescript.Codegen.ZodSchemaGenerator

  describe "translated" do
    test "a plain regex keeps its source" do
      assert SchemaCore.js_regex(~r/^[a-z]+\d{2}$/) == {:ok, "/^[a-z]+\\d{2}$/"}
    end

    test "the i, m and s options become flags" do
      assert SchemaCore.js_regex(~r/^a.b$/ims) == {:ok, "/^a.b$/ims"}
    end

    test "\\A and \\z become ^ and $ without m" do
      assert SchemaCore.js_regex(~r/\Aabc\z/) == {:ok, "/^abc$/"}
    end

    test "an unescaped / is escaped, an escaped one is kept" do
      assert SchemaCore.js_regex(~r{^a/b$}) == {:ok, "/^a\\/b$/"}
      assert SchemaCore.js_regex(~r{^a\/b$}) == {:ok, "/^a\\/b$/"}
    end

    test "an escaped backslash before / leaves the / unescaped in the source" do
      assert SchemaCore.js_regex(~r{^a\\/b$}) == {:ok, "/^a\\\\\\/b$/"}
    end

    test "escaped punctuation, class escapes and \\xHH are kept" do
      assert SchemaCore.js_regex(~r/^\.\-\s\S\w\W\b\x41\n\t$/) ==
               {:ok, "/^\\.\\-\\s\\S\\w\\W\\b\\x41\\n\\t$/"}
    end
  end

  describe "skipped" do
    test "options JavaScript lacks" do
      assert SchemaCore.js_regex(~r/^ \d+ $/x) == {:skip, "the x option"}
      assert SchemaCore.js_regex(~r/^\w+$/u) == {:skip, "the u option"}
      assert SchemaCore.js_regex(~r/^a+$/U) == {:skip, "the U option"}
    end

    test "escapes JavaScript reads differently" do
      assert SchemaCore.js_regex(~r/^abc\Z/) == {:skip, "the escape \\Z"}
      assert SchemaCore.js_regex(~r/^\h+$/) == {:skip, "the escape \\h"}
      assert SchemaCore.js_regex(~r/^\x{41}$/) == {:skip, "the escape \\x{"}
    end

    test "\\A and \\z under m" do
      assert SchemaCore.js_regex(~r/\Aabc\z/m) == {:skip, "the escape \\A under the m option"}
    end

    test "PCRE-only constructs" do
      assert SchemaCore.js_regex(~r/^(?>a+)b$/) == {:skip, "a PCRE-only construct"}
      assert SchemaCore.js_regex(~r/a++b/) == {:skip, "a PCRE-only construct"}
      assert SchemaCore.js_regex(~r/^(?i)abc$/) == {:skip, "a PCRE-only construct"}
    end

    test "zod and valibot leave a comment instead of the check" do
      constraints = [match: ~r/^ \d+ $/x]
      comment = "/* match constraint checked on the server only: the x option */"

      assert ZodSchemaGenerator.format_string(constraints, false) == "z.string() #{comment}"
      assert ValibotSchemaGenerator.format_string(constraints, false) == "v.string() #{comment}"
    end
  end

  # Each translated regex, run by node, matches what the Elixir regex matches.
  test "translations match the same strings in JavaScript" do
    cases = [
      {~r/^abc\z/, ["abc", "abcz", "abc\n"]},
      {~r/\Aabc$/, ["abc", "xabc"]},
      {~r{^a\/b$}, ["a/b", "a\\/b"]},
      {~r{^a/b$}, ["a/b"]},
      {~r/^[A-Z]{2}$/i, ["us", "USA"]},
      {~r/^a.b$/s, ["a\nb"]},
      {~r/^b$/m, ["a\nb"]},
      {~r/^\x41\.\d$/, ["A.1", "AX1"]}
    ]

    checks =
      for {regex, values} <- cases, value <- values do
        {:ok, literal} = SchemaCore.js_regex(regex)

        %{
          regex: inspect(regex),
          literal: literal,
          value: value,
          elixir: Regex.match?(regex, value)
        }
      end

    js = """
    const checks = #{Jason.encode!(checks)};
    const wrong = checks.filter(c => eval(c.literal).test(c.value) !== c.elixir)
      .map(c => `${c.regex} as ${c.literal} on ${JSON.stringify(c.value)}: Elixir ${c.elixir}`);
    console.log(JSON.stringify(wrong));
    """

    {output, 0} = System.cmd("node", ["-e", js], stderr_to_stdout: true)
    assert Jason.decode!(output) == []
  end
end
