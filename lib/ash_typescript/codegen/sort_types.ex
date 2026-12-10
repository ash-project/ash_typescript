# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Codegen.SortTypes do
  @moduledoc false
  # Generates TypeScript sort field `as const` arrays and derived union types for Ash resources.
  #
  # Each resource gets:
  # - `{resourceName}SortFields` — a runtime `as const` array of sortable field names
  # - `{ResourceName}SortField` — a union type derived from the array
  #
  # The fields are the ones the runtime accepts in `sort`
  # (`AshRpc.Introspection.sortable_field?/3`): attributes, aggregates and
  # calculations without required arguments that the manifest doesn't mark
  # unsortable, under their decorated client names, in the manifest's order.

  alias AshTypescript.Codegen.{ClientNames, Helpers}

  def generate_sort_types(resources, resource_lookup) when is_list(resources) do
    Enum.map_join(resources, "\n", &generate_sort_type(&1, resource_lookup))
  end

  def generate_sort_type(resource, resource_lookup) when is_map(resource_lookup) do
    case Map.get(resource_lookup, resource) do
      %Ash.Info.Manifest.Resource{} = api_resource ->
        do_generate_sort_type(resource, api_resource, resource_lookup)

      nil ->
        raise "SortTypes: resource #{inspect(resource)} not found in resource_lookup"
    end
  end

  # Convenience forms — fall back to the cached resource lookup
  def generate_sort_types(resources) when is_list(resources) do
    generate_sort_types(resources, AshTypescript.resource_lookup())
  end

  def generate_sort_type(resource) do
    generate_sort_type(resource, AshTypescript.resource_lookup())
  end

  defp do_generate_sort_type(resource, api_resource, resource_lookup) do
    resource_name = Helpers.build_resource_type_name(resource)

    lookups = %{resource_lookup: resource_lookup}

    # Ash also refuses a type the data layer can't sort (an embedded resource
    # on ETS); the manifest doesn't record it, so such fields stay listed.
    fields =
      api_resource
      |> Ash.Info.Manifest.Resource.all_fields()
      |> Enum.filter(&AshRpc.Introspection.sortable_field?(resource, &1.name, lookups))
      |> Enum.map(&ClientNames.resource_field(api_resource, &1.name))

    if fields == [] do
      ""
    else
      const_name = Helpers.camel_case_prefix(resource_name) <> "SortFields"
      type_name = "#{resource_name}SortField"
      array_items = Enum.map_join(fields, ", ", &"\"#{&1}\"")

      """
      export const #{const_name} = [#{array_items}] as const;
      export type #{type_name} = (typeof #{const_name})[number];
      """
    end
  end
end
