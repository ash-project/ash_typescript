# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Manifest.LegacyTypedConfigWarningTest do
  # Mutates app env, so not async
  use ExUnit.Case, async: false

  @moduletag :ash_typescript

  setup do
    AshTypescript.Test.TestHelpers.restore_application_env_on_exit([
      :typed_controllers,
      :typed_channels,
      :warn_on_missing_channel_returns,
      :input_field_formatter,
      :policies
    ])

    :ok
  end

  test "a leftover typed config key warns at manifest compile time and is not used" do
    Application.put_env(:ash_typescript, :typed_controllers, [AshTypescript.Test.Session])
    Application.put_env(:ash_typescript, :typed_channels, [AshTypescript.Test.OrgChannel])

    module = AshTypescript.Manifest.LegacyTypedConfigWarningTest.Compiled

    stderr =
      ExUnit.CaptureIO.capture_io(:stderr, fn ->
        Module.create(
          module,
          quote do
            use AshTypescript.Manifest,
              otp_app: :ash_typescript,
              domains: [AshTypescript.Test.SecondDomain]
          end,
          Macro.Env.location(__ENV__)
        )
      end)

    assert stderr =~ "config :ash_typescript, :typed_controllers"
    assert stderr =~ "typed_controllers:"
    assert stderr =~ "config :ash_typescript, :typed_channels"
    assert stderr =~ "typed_channels:"

    assert Spark.Dsl.Extension.get_persisted(module, :typed_controllers) == []
    assert Spark.Dsl.Extension.get_persisted(module, :typed_channels) == []
  end

  test "the removed missing-returns toggle warns that it is no longer read" do
    Application.put_env(:ash_typescript, :warn_on_missing_channel_returns, false)

    stderr =
      ExUnit.CaptureIO.capture_io(:stderr, fn ->
        Module.create(
          AshTypescript.Manifest.LegacyTypedConfigWarningTest.MissingReturnsToggle,
          quote do
            use AshTypescript.Manifest,
              otp_app: :ash_typescript,
              domains: [AshTypescript.Test.SecondDomain]
          end,
          Macro.Env.location(__ENV__)
        )
      end)

    assert stderr =~
             "config :ash_typescript, :warn_on_missing_channel_returns is no longer read " <>
               "and is ignored. A typed channel publication without `returns` is now a " <>
               "compile error."
  end

  test "the removed input formatter warns that it is no longer read" do
    Application.put_env(:ash_typescript, :input_field_formatter, :snake_case)

    stderr =
      ExUnit.CaptureIO.capture_io(:stderr, fn ->
        Module.create(
          AshTypescript.Manifest.LegacyTypedConfigWarningTest.InputFormatter,
          quote do
            use AshTypescript.Manifest,
              otp_app: :ash_typescript,
              domains: [AshTypescript.Test.SecondDomain]
          end,
          Macro.Env.location(__ENV__)
        )
      end)

    assert stderr =~
             "config :ash_typescript, :input_field_formatter is no longer read and is " <>
               "ignored. Request keys must now be the client names"
  end

  test "the removed policies key warns that it is no longer read" do
    Application.put_env(:ash_typescript, :policies, show_policy_breakdowns?: true)

    stderr =
      ExUnit.CaptureIO.capture_io(:stderr, fn ->
        Module.create(
          AshTypescript.Manifest.LegacyTypedConfigWarningTest.Policies,
          quote do
            use AshTypescript.Manifest,
              otp_app: :ash_typescript,
              domains: [AshTypescript.Test.SecondDomain]
          end,
          Macro.Env.location(__ENV__)
        )
      end)

    assert stderr =~
             "config :ash_typescript, :policies is no longer read and is ignored. " <>
               "Return true from show_policy_breakdowns?/0 in an RPC profile of your own " <>
               "instead (`use AshTypescript.RpcProfile`). Pass that profile to AshRpc.Plug " <>
               "and AshRpc.Channel, and for typed queries name it on the manifest module: " <>
               "use AshTypescript.Manifest, rpc_profile: MyApp.RpcProfile"
  end

  test "no warning when the keys are unset" do
    Application.delete_env(:ash_typescript, :policies)
    Application.delete_env(:ash_typescript, :typed_controllers)
    Application.delete_env(:ash_typescript, :typed_channels)
    Application.delete_env(:ash_typescript, :warn_on_missing_channel_returns)
    Application.delete_env(:ash_typescript, :input_field_formatter)

    stderr =
      ExUnit.CaptureIO.capture_io(:stderr, fn ->
        Module.create(
          AshTypescript.Manifest.LegacyTypedConfigWarningTest.Clean,
          quote do
            use AshTypescript.Manifest,
              otp_app: :ash_typescript,
              domains: [AshTypescript.Test.SecondDomain]
          end,
          Macro.Env.location(__ENV__)
        )
      end)

    refute stderr =~ "typed_controllers"
    refute stderr =~ "typed_channels"
    refute stderr =~ "warn_on_missing_channel_returns"
    refute stderr =~ "input_field_formatter"
    refute stderr =~ ":policies"
  end
end
