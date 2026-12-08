# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Manifest.PublicationsTest.SharedEvent do
  @moduledoc false
  # Publications sharing one event: `post_changed` with different `returns`,
  # `post_touched` with the same.
  use Ash.Resource, domain: nil, notifiers: [Ash.Notifier.PubSub]

  pub_sub do
    module AshTypescript.Test.TestEndpoint
    prefix "shared_event_posts"

    publish :create, [:id],
      event: "post_changed",
      public?: true,
      returns: :map,
      constraints: [fields: [id: [type: :uuid, allow_nil?: false]]],
      transform: fn notification -> %{id: notification.data.id} end

    publish :update, [:id],
      event: "post_changed",
      public?: true,
      returns: :map,
      constraints: [fields: [touch_count: [type: :integer, allow_nil?: false]]],
      transform: fn _notification -> %{touch_count: 1} end

    publish :create, [:id],
      event: "post_touched",
      public?: true,
      returns: :map,
      constraints: [fields: [id: [type: :uuid, allow_nil?: false]]],
      transform: fn notification -> %{id: notification.data.id} end

    publish :update, [:id],
      event: "post_touched",
      public?: true,
      returns: :map,
      constraints: [fields: [id: [type: :uuid, allow_nil?: false]]],
      transform: fn notification -> %{id: notification.data.id} end
  end

  attributes do
    uuid_primary_key :id
  end

  actions do
    defaults [:read, :create, :update]
  end
end

defmodule AshTypescript.Manifest.PublicationsTest.ChangedChannel do
  @moduledoc false
  use Phoenix.Channel
  use AshTypescript.TypedChannel

  typed_channel do
    topic "shared_event_changed:*"

    resource AshTypescript.Manifest.PublicationsTest.SharedEvent do
      publish :post_changed
    end
  end

  @impl true
  def join(_topic, _payload, socket), do: {:ok, socket}
end

defmodule AshTypescript.Manifest.PublicationsTest.TouchedChannel do
  @moduledoc false
  use Phoenix.Channel
  use AshTypescript.TypedChannel

  typed_channel do
    topic "shared_event_touched:*"

    resource AshTypescript.Manifest.PublicationsTest.SharedEvent do
      publish :post_touched
    end
  end

  @impl true
  def join(_topic, _payload, socket), do: {:ok, socket}
end

defmodule AshTypescript.Manifest.PublicationsTest do
  use ExUnit.Case, async: true

  alias AshTypescript.Manifest.{Custom, Publication}
  alias AshTypescript.Test.InlineManifest
  alias AshTypescript.Test.PublicationFixtures.{Feed, FeedChannel}

  @moduletag :ash_typescript

  setup_all do
    %{manifest: InlineManifest.build!(typed_controllers: [], typed_channels: [FeedChannel])}
  end

  test "configured channel events are stored (default manifest)" do
    assert %Publication{
             channel_module: AshTypescript.Test.OrgChannel,
             event: "item_created",
             returns: %Ash.Info.Manifest.Type{}
           } =
             Custom.publication(
               nil,
               AshTypescript.Test.OrgChannel,
               AshTypescript.Test.ChannelItem,
               "item_created"
             )
  end

  # A declared event without `returns`, or with a resource payload, is
  # rejected when the manifest compiles: see plain_data_test.exs.
  test "declared events are stored with their returns type", %{manifest: m} do
    assert %Publication{
             channel_module: FeedChannel,
             event: "item_pushed",
             returns: %Ash.Info.Manifest.Type{kind: :map}
           } = Custom.publication(m, FeedChannel, Feed, "item_pushed")

    assert %Publication{returns: %Ash.Info.Manifest.Type{kind: :keyword}} =
             Custom.publication(m, FeedChannel, Feed, "count_pushed")
  end

  test "undeclared publications are not stored", %{manifest: m} do
    refute Enum.any?(Custom.publications(m), &(&1.resource == Feed and &1.event == "create"))
    assert length(Custom.publications(m)) == 2
  end

  test "publications/1 order is deterministic", %{manifest: m} do
    pubs = Custom.publications(m)
    assert pubs == Enum.sort_by(pubs, &{&1.channel_module, &1.resource, &1.event})
  end

  test "redecorate/2 rebuilds publication payload client names", %{manifest: m} do
    pascal = AshTypescript.Manifest.redecorate(m, output_formatter: :pascal_case)

    assert %Publication{returns: %{custom: %{ash_rpc: %{field_names: %{id: "id"}}}}} =
             Custom.publication(m, FeedChannel, Feed, "item_pushed")

    assert %Publication{returns: returns} =
             Custom.publication(pascal, FeedChannel, Feed, "item_pushed")

    assert returns.custom.ash_rpc.field_names == %{id: "Id"}
    assert returns.custom.ash_rpc.client_field_names == %{"Id" => :id}

    assert %Publication{returns: %{custom: %{ash_rpc: %{field_names: %{count: "Count"}}}}} =
             Custom.publication(pascal, FeedChannel, Feed, "count_pushed")
  end

  test "the same publication declared by two channels is stored once per channel" do
    channels = [AshTypescript.Test.OrgChannel, AshTypescript.Test.TypedChannel.StaticTopicChannel]
    m = InlineManifest.build!(typed_controllers: [], typed_channels: channels)

    for channel <- channels do
      assert %Publication{channel_module: ^channel} =
               Custom.publication(m, channel, AshTypescript.Test.ChannelItem, "item_created")
    end
  end

  test "the manifest stores the listed typed channels" do
    listed =
      Enum.sort([
        AshTypescript.Test.OrgChannel,
        AshTypescript.Test.ContentFeedChannel,
        AshTypescript.Test.ModerationChannel,
        AshTypescript.Test.FullActivityChannel,
        AshTypescript.Test.TrackerChannel
      ])

    assert Custom.typed_channels(AshTypescript.Test.Manifest) == listed

    pascal =
      AshTypescript.Manifest.redecorate(AshTypescript.manifest(), output_formatter: :pascal_case)

    assert Custom.typed_channels(pascal) == listed
  end

  test "a manifest without listed channels stores none", %{manifest: m} do
    assert Custom.typed_channels(m) == [FeedChannel]
    assert Custom.typed_channels(InlineManifest.build!(typed_channels: [])) == []
  end

  describe "an event matching several publications of a resource" do
    alias AshTypescript.Manifest.PublicationsTest.{ChangedChannel, SharedEvent, TouchedChannel}

    test "with different returns is a manifest compile error" do
      # InlineManifest.build! wraps the error; compile the manifest directly.
      error =
        assert_raise Spark.Error.DslError, fn ->
          Module.create(
            __MODULE__.SharedEventManifest,
            quote do
              use AshTypescript.Manifest,
                otp_app: :ash_typescript,
                domains: [AshTypescript.Test.SecondDomain],
                typed_channels: [unquote(ChangedChannel)]
            end,
            Macro.Env.location(__ENV__)
          )
        end

      assert error.message ==
               "AshTypescript.Manifest.PublicationsTest.ChangedChannel publication \"post_changed\" " <>
                 "of AshTypescript.Manifest.PublicationsTest.SharedEvent matches 2 publications " <>
                 "(actions :create, :update) with different `returns`.\n\n" <>
                 "An event has one payload type: give these publications the same `returns`, " <>
                 "or give them different `event:` names and declare each in the channel."
    end

    test "with the same returns is stored once" do
      m = InlineManifest.build!(typed_controllers: [], typed_channels: [TouchedChannel])

      assert [%Publication{event: "post_touched", returns: %Ash.Info.Manifest.Type{kind: :map}}] =
               Enum.filter(Custom.publications(m), &(&1.resource == SharedEvent))
    end
  end
end
