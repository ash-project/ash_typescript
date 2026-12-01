# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Manifest.AccessInvariantTest do
  @moduledoc """
  Membership in the manifest decides how names are spelled for clients, never
  what an RPC request can call or load. Route and publication data must leave
  the wire entrypoints and every RPC gate unchanged.
  """
  use ExUnit.Case, async: true

  alias AshTypescript.Test.InlineManifest

  @moduletag :ash_typescript

  setup_all do
    without = InlineManifest.build!(typed_controllers: [], typed_channels: [])

    with_typed =
      InlineManifest.build!(
        typed_controllers: [AshTypescript.Test.Session],
        typed_channels:
          Spark.Dsl.Extension.get_persisted(AshTypescript.Test.Manifest, :typed_channels)
      )

    %{without: without, with_typed: with_typed}
  end

  test "entrypoints are identical with and without typed modules", %{without: a, with_typed: b} do
    assert AshTypescript.Manifest.Custom.routes(a) == []
    assert AshTypescript.Manifest.Custom.routes(b) != []
    assert a.entrypoints == b.entrypoints
    assert AshRpc.Manifest.ash_rpc!(a).entrypoints == AshRpc.Manifest.ash_rpc!(b).entrypoints
  end

  test "resources and their exposure are identical with and without typed modules", %{
    without: a,
    with_typed: b
  } do
    assert AshTypescript.resource_lookup(a) == AshTypescript.resource_lookup(b)

    # So a relationship to an unexposed resource stays unknown_field at runtime
    # (ash_rpc's field_selector_test.exs)
    assert %Ash.Info.Manifest.Resource{} =
             not_exposed = AshTypescript.resource_lookup(b)[AshTypescript.Test.NotExposed]

    refute AshRpc.Manifest.Custom.exposed?(not_exposed)
  end

  # A resource can't be brought in by a route or a publication: resource
  # arguments, results and payloads are rejected when the manifest compiles
  # (plain_data_test.exs).
end
