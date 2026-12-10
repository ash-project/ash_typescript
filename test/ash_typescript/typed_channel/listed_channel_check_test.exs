# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.TypedChannel.ListedChannelCheckTest do
  # A listed channel none of whose events exists stores no publication, so
  # codegen finds it only through the manifest's `typed_channels:` list.
  use ExUnit.Case, async: true

  alias AshTypescript.Codegen.TypeDiscovery
  alias AshTypescript.Test.{CodegenTestHelper, InlineManifest}

  @moduletag :ash_typescript

  @channel __MODULE__.OnlyMissingEventChannel

  setup_all do
    # Defined here, in a stderr capture: the module fails its own verifier,
    # and the warning Spark prints for that would land in the test output.
    ExUnit.CaptureIO.capture_io(:stderr, fn ->
      unless Code.ensure_loaded?(@channel) do
        defmodule OnlyMissingEventChannel do
          use Phoenix.Channel
          use AshTypescript.TypedChannel

          def join(_topic, _payload, socket), do: {:ok, socket}

          typed_channel do
            topic "only_missing:*"

            resource AshTypescript.Test.ChannelItem do
              publish :nonexistent_event
            end
          end
        end
      end
    end)

    %{manifest: InlineManifest.build!(typed_controllers: [], typed_channels: [@channel])}
  end

  test "the channel stores no publication but is listed", %{manifest: manifest} do
    assert AshTypescript.Manifest.Custom.publications(manifest) == []
    assert AshTypescript.Manifest.Custom.typed_channels(manifest) == [@channel]
  end

  test "a listed channel none of whose events exist fails codegen", %{manifest: manifest} do
    assert {:error, message} =
             CodegenTestHelper.generate_files(:ash_typescript, manifest: manifest)

    assert message =~ "No publication with event :nonexistent_event found on"
    assert message =~ inspect(AshTypescript.Test.ChannelItem)
  end

  test "such a channel isn't reported as unlisted", %{manifest: manifest} do
    assert TypeDiscovery.build_unlisted_typed_modules_warning(
             :ash_typescript,
             [@channel],
             manifest
           ) == nil
  end
end
