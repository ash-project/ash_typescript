# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Manifest.RpcProfileOptionTest do
  # `rpc_profile:` on `use AshTypescript.Manifest`. Its effect on typed queries
  # is tested in rpc/run_typed_query_test.exs.
  use ExUnit.Case, async: true

  alias AshTypescript.Manifest.Custom
  alias AshTypescript.Test.InlineManifest

  @domains [AshTypescript.Test.SecondDomain]

  # No such module: the option is only stored, so the manifest compiles without
  # it, and a change to the profile doesn't recompile the manifest.
  @profile NotCompiled.RpcProfile

  test "is stored on the manifest without loading the module" do
    manifest = InlineManifest.build!(domains: @domains, rpc_profile: @profile, body: nil)
    assert Custom.rpc_profile(manifest) == @profile
  end

  test "is kept by redecorate/2" do
    manifest =
      [domains: @domains, rpc_profile: @profile, body: nil]
      |> InlineManifest.build!()
      |> AshTypescript.Manifest.redecorate(output_formatter: :snake_case)

    assert Custom.rpc_profile(manifest) == @profile
  end

  test "defaults to AshTypescript.RpcProfile" do
    manifest = InlineManifest.build!(domains: @domains, body: nil)
    assert Custom.rpc_profile(manifest) == AshTypescript.RpcProfile
    assert Custom.rpc_profile() == AshTypescript.RpcProfile
  end
end
