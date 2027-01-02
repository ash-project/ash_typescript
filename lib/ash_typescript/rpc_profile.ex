# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.RpcProfile do
  @moduledoc """
  ash_typescript's `AshRpc.Profile`. Use it with `AshRpc.run_action/4`,
  `AshRpc.validate_action/4`, `AshRpc.Plug` and `AshRpc.Channel`.

  The error handler comes from each domain's `typescript_rpc` section
  (`error_handler`). The settings that send clients more about an error
  (`show_error_details?/0`, `show_policy_breakdowns?/0` and
  `show_raised_errors?/0`) are `false`. With `show_error_details?/0` `true` in
  your own profile, request errors a stale client can cause point at
  regenerating the TypeScript file (`stale_client_hint/0`), and
  `action_not_found` points at the domain's rpc block
  (`action_not_found_suggestion/0`).

  ## Your own profile

  `use AshTypescript.RpcProfile` defines every `AshRpc.Profile` callback as
  this module does, and each can be overridden; an override can call `super`:

      defmodule MyApp.RpcProfile do
        use AshTypescript.RpcProfile

        # Only `true` in development (config/dev.exs).
        @debug_errors? Application.compile_env(:my_app, :rpc_debug_errors?, false)

        @impl AshRpc.Profile
        def show_error_details?, do: @debug_errors?

        @impl AshRpc.Profile
        def show_policy_breakdowns?, do: @debug_errors?

        @impl AshRpc.Profile
        def show_raised_errors?, do: @debug_errors?
      end

  Pass it wherever this module would go (`AshRpc.Plug`, `AshRpc.Channel` and
  `AshRpc.run_action/4`), and name it on the manifest module, where
  `AshTypescript.run_typed_query/4` finds it:

      use AshTypescript.Manifest, otp_app: :my_app, rpc_profile: MyApp.RpcProfile

  An app can have several, such as one per endpoint.
  """

  use AshRpc.Profile

  @callbacks AshRpc.Profile.behaviour_info(:callbacks)

  defmacro __using__(opts) do
    if opts != [] do
      raise ArgumentError,
            "use AshTypescript.RpcProfile takes no options, got: #{Macro.to_string(opts)}. " <>
              "Override a callback instead, such as manifest/0."
    end

    delegates =
      for {name, arity} <- @callbacks do
        args = Macro.generate_arguments(arity, __MODULE__)

        quote do
          @impl AshRpc.Profile
          defdelegate unquote(name)(unquote_splicing(args)), to: AshTypescript.RpcProfile
        end
      end

    quote do
      @behaviour AshRpc.Profile
      unquote_splicing(delegates)
      defoverridable AshRpc.Profile
    end
  end

  @impl AshRpc.Profile
  def manifest, do: AshTypescript.manifest()

  @impl AshRpc.Profile
  def error_handler(nil), do: nil

  def error_handler(domain) do
    with true <- function_exported?(domain, :spark_dsl_config, 0),
         {:ok, handler} <-
           Spark.Dsl.Extension.fetch_opt(domain, [:typescript_rpc], :error_handler) do
      handler
    else
      _ -> {AshRpc.DefaultErrorHandler, :handle_error, []}
    end
  end

  @doc """
  The `details.hint` added to request errors a stale generated client can cause:
  regenerate the TypeScript file.
  """
  @impl AshRpc.Profile
  def stale_client_hint do
    "This error is most likely happening because the generated typescript file used is not up to date with the running backend. Check that you are using the latest generated file, and/or that a new file has been generated after the last backend changes."
  end

  @doc "The `details.suggestion` on `action_not_found`: check the domain's rpc block."
  @impl AshRpc.Profile
  def action_not_found_suggestion,
    do: "Check that the action is properly configured in your domain's rpc block"
end
