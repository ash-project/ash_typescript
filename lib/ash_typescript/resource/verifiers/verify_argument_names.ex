# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Resource.Verifiers.VerifyArgumentNames do
  @moduledoc false
  # Verifies that every `argument_names` entry names a declared argument of an
  # existing action.
  #
  # An entry's client name wins over the name of a resource field the argument
  # shares a name with (ash_rpc gives an action input its override first), so an
  # entry for an attribute the action accepts would rename that field on input
  # only. Such an attribute takes its client name from `field_names`.
  #
  # Whether a client name is a TypeScript identifier is checked with every other
  # client name when the manifest compiles (`AshTypescript.Manifest.NameCheck`).

  use Spark.Dsl.Verifier
  alias Spark.Dsl.Verifier

  @impl true
  def verify(dsl) do
    resource = Verifier.get_persisted(dsl, :module)

    dsl
    |> Verifier.get_option([:typescript], :argument_names)
    |> Enum.flat_map(fn {action_name, mappings} ->
      problems(dsl, resource, action_name, mappings)
    end)
    |> case do
      [] -> :ok
      problems -> {:error, error(problems)}
    end
  end

  defp problems(dsl, resource, action_name, mappings) do
    case Ash.Resource.Info.action(dsl, action_name) do
      nil ->
        ["- Action #{inspect(action_name)} does not exist on #{inspect(resource)}"]

      action ->
        arguments = MapSet.new(action.arguments, & &1.name)
        accepted = MapSet.new(Map.get(action, :accept) || [])

        for {name, _client_name} <- mappings, not MapSet.member?(arguments, name) do
          where = "#{inspect(name)} of action #{inspect(action_name)} on #{inspect(resource)}"

          if MapSet.member?(accepted, name),
            do:
              "- #{where} is an attribute the action accepts, not an argument: " <>
                "give it its client name with field_names",
            else: "- #{where} is not an argument of the action"
        end
    end
  end

  defp error(problems) do
    Spark.Error.DslError.exception(
      message: """
      Invalid argument_names configuration found:

      #{Enum.join(problems, "\n")}
      """
    )
  end
end
