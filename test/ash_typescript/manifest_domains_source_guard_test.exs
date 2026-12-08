# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.ManifestDomainsSourceGuardTest do
  @moduledoc """
  The manifest is the only source of domains. `BuildManifest` resolves them
  (the manifest module's `domains:`, else `Ash.Info.domains(otp_app)`) and
  stores them under `custom.ash_typescript.domains`; codegen and the
  manifest verifiers read them through `AshTypescript.Manifest.Custom.domains/1`.
  Anything else calling `Ash.Info.domains/1` would generate or check the
  otp_app's domains instead of the manifest's.

  The scan walks each file's AST, so docs and comments that mention the
  function don't count.
  """
  use ExUnit.Case, async: true

  @root Path.expand("../..", __DIR__)

  @allowed %{
    "lib/ash_typescript/manifest/transformers/build_manifest.ex" =>
      "resolves the manifest's domains when no `domains:` is given"
  }

  test "only BuildManifest calls Ash.Info.domains" do
    offenders =
      for path <- @root |> Path.join("lib/**/*.ex") |> Path.wildcard() |> Enum.sort(),
          rel = Path.relative_to(path, @root),
          not Map.has_key?(@allowed, rel),
          line <- path |> File.read!() |> domains_calls(),
          do: "#{rel}:#{line}"

    assert offenders == [],
           "read domains from the manifest (AshTypescript.Manifest.Custom.domains/1):\n" <>
             Enum.join(offenders, "\n")
  end

  defp domains_calls(source) do
    {_ast, lines} =
      source
      |> Code.string_to_quoted!()
      |> Macro.prewalk([], fn
        {{:., meta, [{:__aliases__, _, [:Ash, :Info]}, :domains]}, _, _} = node, acc ->
          {node, [meta[:line] | acc]}

        {:&, meta, [{:/, _, [{{:., _, [{:__aliases__, _, [:Ash, :Info]}, :domains]}, _, _}, _]}]} =
            node,
        acc ->
          {node, [meta[:line] | acc]}

        node, acc ->
          {node, acc}
      end)

    Enum.reverse(lines)
  end
end
