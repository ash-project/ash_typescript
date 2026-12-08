# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.TypedChannel.Info do
  @moduledoc """
  Provides introspection functions for AshTypescript.TypedChannel configuration
  and for the `Ash.Notifier.PubSub` publications typed channels reference.
  """

  use Spark.InfoGenerator,
    extension: AshTypescript.TypedChannel.Dsl,
    sections: [:typed_channel]

  @doc """
  The `Ash.Notifier.PubSub` publications matching `event`, in declaration order.

  Accepts either the resource module or an already-fetched publication list.
  Matching falls back to the action name for publications with no `event:`.
  Several publications of a resource may share an event (one per action, for
  example); the manifest requires them to have the same `returns`.
  """
  @spec find_publications(module() | [struct()], String.t()) :: [struct()]
  def find_publications(resource, event) when is_atom(resource) do
    resource
    |> Ash.Notifier.PubSub.Info.publications()
    |> find_publications(event)
  end

  def find_publications(publications, event) when is_list(publications) do
    Enum.filter(publications, fn pub -> to_string(pub.event || pub.action) == event end)
  end

  @doc "Whether or not a given module uses the AshTypescript.TypedChannel DSL."
  @spec typed_channel?(module()) :: boolean()
  def typed_channel?(module) when is_atom(module) do
    Spark.Dsl.is?(module, AshTypescript.TypedChannel)
  rescue
    _ -> false
  end
end
