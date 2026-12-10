# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.PolicyBreakdownConfigTest do
  # config :ash_typescript, policies: reaches the errors through
  # AshTypescript.RpcProfile.show_policy_breakdowns?/0. ash_rpc's
  # error_protocol_test.exs tests the error protocol itself.
  use ExUnit.Case
  import AshTypescript.Test.TestHelpers, only: [rpc_runtime: 0]

  @moduletag :ash_typescript

  # Snapshot the global config this module mutates so it cannot leak into
  # later test modules.
  setup_all do
    AshTypescript.Test.TestHelpers.restore_application_env_on_exit([:policies])
    AshTypescript.Test.TestHelpers.restore_application_env_on_exit([:policies], :ash)
  end

  describe "config :ash_typescript, policies:" do
    test "Forbidden policy error includes breakdown in message when ash_typescript config enabled" do
      Application.put_env(:ash_typescript, :policies, show_policy_breakdowns?: true)

      error =
        Ash.Error.Forbidden.Policy.exception(
          resource: AshTypescript.Test.Todo,
          action: :read,
          policies: [
            %Ash.Policy.Policy{
              description: "Only admins can read",
              condition: [{Ash.Policy.Check.Expression, [expr: true]}],
              policies: [
                %Ash.Policy.Check{
                  check: {Ash.Policy.Check.Expression, [expr: {:_actor, :role}]},
                  check_module: Ash.Policy.Check.Expression,
                  check_opts: [expr: {:_actor, :role}],
                  type: :authorize_if
                }
              ],
              bypass?: false,
              access_type: :strict
            }
          ],
          facts: %{
            {Ash.Policy.Check.Expression, [expr: true]} => true,
            {Ash.Policy.Check.Expression, [expr: {:_actor, :role}]} => false
          },
          must_pass_strict_check?: false
        )

      [result] = AshRpc.Errors.to_errors(rpc_runtime(), error)

      # Message contains the formatted policy report
      assert result.message =~ "Only admins can read"
      assert result.message =~ "Policy Breakdown"
      # short_message stays static
      assert result.short_message == "Forbidden"
    after
      Application.delete_env(:ash_typescript, :policies)
    end
  end
end
