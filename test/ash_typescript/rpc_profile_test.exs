# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.RpcProfileTest do
  use ExUnit.Case, async: false

  alias AshTypescript.RpcProfile

  test "manifest/0 is the configured, ash_rpc-decorated manifest" do
    assert AshRpc.Manifest.ash_rpc(RpcProfile.manifest())
  end

  test "error_handler/1 reads the typescript_rpc DSL and is nil before resolution" do
    assert RpcProfile.error_handler(nil) == nil

    assert RpcProfile.error_handler(AshTypescript.Test.Domain) ==
             {AshRpc.DefaultErrorHandler, :handle_error, []}
  end

  defmodule ShowRaisedErrorsDomain do
    use Ash.Domain, extensions: [AshTypescript.Rpc], validate_config_inclusion?: false

    typescript_rpc do
      show_raised_errors? true
    end
  end

  test "show_raised_errors?/1 reads the typescript_rpc DSL" do
    assert RpcProfile.show_raised_errors?(nil) == false
    assert RpcProfile.show_raised_errors?(AshTypescript.Test.Domain) == false
    assert RpcProfile.show_raised_errors?(ShowRaisedErrorsDomain) == true
  end

  test "show_policy_breakdowns?/0 reads config :ash_typescript, :policies" do
    AshTypescript.Test.TestHelpers.restore_application_env_on_exit([:policies])
    Application.put_env(:ash_typescript, :policies, show_policy_breakdowns?: true)
    assert RpcProfile.show_policy_breakdowns?()
    Application.delete_env(:ash_typescript, :policies)
    refute RpcProfile.show_policy_breakdowns?()
  end

  defmodule NonRescuingManifest do
    use AshTypescript.Manifest,
      otp_app: :ash_typescript,
      domains: [],
      rescue_exceptions?: false
  end

  test "rescue_exceptions?/0 reads the configured manifest module's option, true by default" do
    assert RpcProfile.rescue_exceptions?() == true

    AshTypescript.Test.TestHelpers.restore_application_env_on_exit([:manifest])
    Application.put_env(:ash_typescript, :manifest, NonRescuingManifest)
    assert RpcProfile.rescue_exceptions?() == false
  end

  test "stale_client_hint/0 points at the generated TypeScript file" do
    assert RpcProfile.stale_client_hint() =~ "generated typescript file"

    error =
      AshRpc.ErrorBuilder.build_error_response(
        AshRpc.Runtime.new(RpcProfile),
        {:action_not_found, "missing"}
      )

    assert error.details.hint == RpcProfile.stale_client_hint()
  end

  test "action_not_found_suggestion/0 is the details.suggestion of action_not_found" do
    assert RpcProfile.action_not_found_suggestion() ==
             "Check that the action is properly configured in your domain's rpc block"

    error =
      AshRpc.ErrorBuilder.build_error_response(
        AshRpc.Runtime.new(RpcProfile),
        {:action_not_found, "missing"}
      )

    assert error.details.suggestion == RpcProfile.action_not_found_suggestion()
  end
end
