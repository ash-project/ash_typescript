# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.EntrypointResolutionTest do
  use ExUnit.Case, async: true

  test "every rpc_action name resolves to exactly one decorated entrypoint" do
    from_dsl =
      for domain <- Ash.Info.domains(:ash_typescript),
          %{resource: resource, rpc_actions: rpc_actions} <-
            AshTypescript.Rpc.Info.typescript_rpc(domain),
          rpc <- rpc_actions do
        {to_string(rpc.name), resource, rpc.action}
      end

    on_the_wire =
      for {name, e} <- AshRpc.Manifest.entrypoint_lookup(AshTypescript.manifest()),
          do: {name, e.resource, e.action}

    assert Enum.sort(from_dsl) == Enum.sort(on_the_wire)
  end
end
