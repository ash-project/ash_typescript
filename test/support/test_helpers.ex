# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Test.TestHelpers do
  @moduledoc """
  Common test helpers and utilities for AshTypescript test suite.

  This module provides reusable functions for:
  - Phoenix.Conn and runtime setup for RPC testing
  - Snapshotting and restoring application config
  - The comments the typed-query tests run against
  """

  import Phoenix.ConnTest
  import Plug.Conn

  @doc """
  Creates a properly configured Plug.Conn for RPC testing.

  Returns a Plug.Conn with:
  - ash private data (actor: nil, tenant: nil)
  - context assignment
  """
  def build_rpc_conn do
    build_conn()
    |> put_private(:ash, %{actor: nil})
    |> Ash.PlugHelpers.set_tenant(nil)
    |> assign(:context, %{})
  end

  @doc """
  The `AshRpc.Runtime` for `AshTypescript.RpcProfile` against the configured
  test manifest - what the RPC pipeline stages (`AshRpc.Pipeline`,
  `AshRpc.RequestedFieldsProcessor`, `AshRpc.ResultProcessor`, ...) receive.
  """
  def rpc_runtime, do: AshRpc.Runtime.new(AshTypescript.RpcProfile)

  @doc """
  Parses a request for `action` selecting `fields` (wire names) through
  `AshRpc.Pipeline.parse_request/3`, without running it.
  """
  def parse_selection(action, fields) do
    AshRpc.Pipeline.parse_request(
      rpc_runtime(),
      AshRpc.Context.from_source(%Plug.Conn{}),
      %{"action" => action, "fields" => fields}
    )
  end

  @rpc_hook_config_keys [
    :rpc_action_before_request_hook,
    :rpc_action_after_request_hook,
    :rpc_validation_before_request_hook,
    :rpc_validation_after_request_hook,
    :rpc_action_hook_context_type,
    :rpc_validation_hook_context_type,
    :rpc_action_before_channel_push_hook,
    :rpc_action_after_channel_response_hook,
    :rpc_validation_before_channel_push_hook,
    :rpc_validation_after_channel_response_hook,
    :rpc_action_channel_hook_context_type,
    :rpc_validation_channel_hook_context_type
  ]

  @doc """
  The full set of RPC lifecycle hook config keys (HTTP and channel).

  Pass these to `restore_application_env_on_exit/2` from any test that reads or
  mutates hook configuration, so the values from `config/config.exs` survive.
  """
  def rpc_hook_config_keys, do: @rpc_hook_config_keys

  @doc """
  Snapshots the given application env keys and restores them when the test exits.

  Call this from a `setup` block before mutating global config. It does not
  wrap the test body, so individual tests stay free to
  `put_env`/`delete_env` whatever they need - every key
  listed here is returned to its original value (or deleted again if it was
  originally unset) regardless of which path the test took.

  Without this, a test that ends by deleting a key leaves it deleted for every
  later test in the run, since deleting is not the same as restoring the value
  configured in `config/config.exs`.

  ## Examples

      setup do
        AshTypescript.Test.TestHelpers.restore_application_env_on_exit(
          AshTypescript.Test.TestHelpers.rpc_hook_config_keys()
        )
      end
  """
  def restore_application_env_on_exit(keys, app \\ :ash_typescript) do
    originals = Enum.map(keys, fn key -> {key, Application.fetch_env(app, key)} end)

    ExUnit.Callbacks.on_exit(fn ->
      Enum.each(originals, fn
        {key, {:ok, value}} -> Application.put_env(app, key, value)
        {key, :error} -> Application.delete_env(app, key)
      end)
    end)

    :ok
  end

  @doc """
  Creates four comments on `todo` by `user` for the typed-query envelope
  tests, and returns their ids by content: Ann "alpha", Bob "charlie" (the
  only helpful one), Ann "delta" and Cy "zulu".
  """
  def create_typed_query_comments!(todo, user) do
    for {author, content, helpful?} <- [
          {"Ann", "alpha", false},
          {"Bob", "charlie", true},
          {"Ann", "delta", false},
          {"Cy", "zulu", false}
        ],
        into: %{} do
      comment =
        AshTypescript.Test.TodoComment
        |> Ash.Changeset.for_create(:create, %{
          content: content,
          author_name: author,
          is_helpful: helpful?,
          user_id: user.id,
          todo_id: todo.id
        })
        |> Ash.create!()

      {content, comment.id}
    end
  end
end
