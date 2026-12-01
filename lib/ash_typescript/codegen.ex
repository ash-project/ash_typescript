# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Codegen do
  @moduledoc false
  # Delegates a few codegen helpers (used by SharedTypesGenerator, FunctionCore,
  # InputTypes and tests); the entry point is
  # `AshTypescript.Codegen.Orchestrator.generate/2`. It delegates to:
  #
  # - `TypeAliases` - Generates TypeScript type aliases for Ash types
  # - `ResourceSchemas` - Generates resource schemas (output and input)
  # - `TypeMapper` - Maps Ash types to TypeScript types
  # - `Helpers` - Shared utility functions

  alias AshTypescript.Codegen.{
    Helpers,
    ResourceSchemas,
    TypeAliases,
    TypeMapper
  }

  @doc false
  defdelegate generate_ash_type_aliases(resources), to: TypeAliases

  defdelegate generate_all_schemas_for_resources(
                resources,
                allowed_resources,
                resources_needing_input_schema \\ []
              ),
              to: ResourceSchemas

  @doc false
  defdelegate generate_unified_resource_schema(resource, allowed_resources), to: ResourceSchemas

  defdelegate get_ts_type(type_and_constraints, select_and_loads \\ nil), to: TypeMapper
  defdelegate get_ts_input_type(attr), to: TypeMapper
  defdelegate build_map_type(container, select \\ nil), to: TypeMapper
  defdelegate build_resource_type_name(resource_module), to: Helpers
end
