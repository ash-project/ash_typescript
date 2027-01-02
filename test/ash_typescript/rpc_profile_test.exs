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

  defmodule HandlerDomain do
    use Ash.Domain, extensions: [AshTypescript.Rpc], validate_config_inclusion?: false

    typescript_rpc do
      error_handler {AshTypescript.RpcProfileTest, :handle_error, []}
    end
  end

  def handle_error(error, _context), do: error

  test "error_handler/1 is the domain's own error_handler" do
    assert RpcProfile.error_handler(HandlerDomain) == {__MODULE__, :handle_error, []}
  end

  test "the settings that show internals are off" do
    assert RpcProfile.show_error_details?() == false
    assert RpcProfile.show_policy_breakdowns?() == false
    assert RpcProfile.show_raised_errors?() == false
  end

  test "show_policy_breakdowns?/0 doesn't read config :ash_typescript, :policies" do
    AshTypescript.Test.TestHelpers.restore_application_env_on_exit([:policies])
    Application.put_env(:ash_typescript, :policies, show_policy_breakdowns?: true)
    assert RpcProfile.show_policy_breakdowns?() == false
  end

  defmodule DetailsProfile do
    use AshTypescript.RpcProfile

    @impl AshRpc.Profile
    def show_error_details?, do: true
  end

  test "stale_client_hint/0 points at the generated TypeScript file" do
    assert RpcProfile.stale_client_hint() =~ "generated typescript file"

    error =
      AshRpc.ErrorBuilder.build_error_response(
        AshRpc.Runtime.new(DetailsProfile),
        {:action_not_found, "missing"}
      )

    assert error.details.hint == RpcProfile.stale_client_hint()
  end

  test "action_not_found_suggestion/0 is the details.suggestion of action_not_found" do
    assert RpcProfile.action_not_found_suggestion() ==
             "Check that the action is properly configured in your domain's rpc block"

    error =
      AshRpc.ErrorBuilder.build_error_response(
        AshRpc.Runtime.new(DetailsProfile),
        {:action_not_found, "missing"}
      )

    assert error.details.suggestion == RpcProfile.action_not_found_suggestion()
  end

  describe "use AshTypescript.RpcProfile" do
    defmodule DefaultsProfile do
      use AshTypescript.RpcProfile
    end

    defmodule CustomProfile do
      use AshTypescript.RpcProfile

      @impl AshRpc.Profile
      def show_error_details?, do: true

      @impl AshRpc.Profile
      def error_handler(nil), do: {__MODULE__, :handle_error, []}
      def error_handler(domain), do: super(domain)
    end

    test "defines every AshRpc.Profile callback with AshTypescript.RpcProfile's result" do
      domains = [nil, AshTypescript.Test.Domain, HandlerDomain]

      for {name, arity} <- AshRpc.Profile.behaviour_info(:callbacks) do
        argument_lists = if arity == 0, do: [[]], else: Enum.map(domains, &[&1])

        for args <- argument_lists do
          assert apply(DefaultsProfile, name, args) == apply(RpcProfile, name, args),
                 "#{name}/#{arity} with #{inspect(args)}"
        end
      end
    end

    test "takes no options" do
      message =
        "use AshTypescript.RpcProfile takes no options, got: [manifest: MyApp.Manifest]. " <>
          "Override a callback instead, such as manifest/0."

      assert_raise ArgumentError, message, fn ->
        Code.compile_quoted(
          quote do
            defmodule AshTypescript.RpcProfileTest.WithOptions do
              use AshTypescript.RpcProfile, manifest: MyApp.Manifest
            end
          end
        )
      end
    end

    test "callbacks can be overridden, and an override can call super" do
      assert CustomProfile.show_error_details?()
      assert CustomProfile.error_handler(nil) == {CustomProfile, :handle_error, []}

      assert CustomProfile.error_handler(HandlerDomain) == RpcProfile.error_handler(HandlerDomain)

      assert CustomProfile.stale_client_hint() == RpcProfile.stale_client_hint()
    end
  end
end
