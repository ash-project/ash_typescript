# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Manifest.Verifiers.VerifyUniqueTypeNames do
  @moduledoc false
  # Compile-time check that the resources of the manifest (its resources and
  # embedded resources) have distinct TypeScript type names: codegen derives
  # every exported resource name (`XResourceSchema`, `XFilterInput`, …) from
  # it. A manifest verifier, so it checks the manifest's resources, whatever
  # the otp_app's domains are; a resource verifier can't read the manifest,
  # which depends on the resources.

  use Spark.Dsl.Verifier

  alias Ash.Info.Manifest
  alias AshTypescript.Manifest.Custom
  alias Spark.Dsl.Verifier

  @impl true
  def verify(dsl) do
    do_verify(Verifier.get_persisted(dsl, :manifest), Verifier.get_persisted(dsl, :module))
  end

  defp do_verify(%Manifest{} = manifest, module) do
    embedded =
      for %Manifest.Type{kind: :embedded_resource, resource: %Manifest.Resource{} = resource} <-
            manifest.types,
          do: resource

    duplicates =
      (manifest.resources ++ embedded)
      |> Enum.uniq_by(& &1.module)
      |> Enum.group_by(&Custom.type_name/1, & &1.module)
      |> Enum.reject(fn {name, modules} -> is_nil(name) or length(modules) < 2 end)
      |> Enum.sort()

    case duplicates do
      [] ->
        :ok

      _ ->
        lines =
          Enum.map(duplicates, fn {name, modules} ->
            "Type name #{inspect(name)} is used by: " <>
              (modules |> Enum.sort() |> Enum.map_join(", ", &inspect/1))
          end)

        {:error,
         Spark.Error.DslError.exception(
           module: module,
           path: [:resources],
           message: """
           Duplicate TypeScript type names found:
           #{Enum.join(lines, "\n")}

           Each resource in the manifest needs its own type name: set another `type_name` \
           in the `typescript` block of all but one of them.
           """
         )}
    end
  end

  defp do_verify(_manifest, _module), do: :ok
end
