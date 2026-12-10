# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Manifest.Route do
  @moduledoc """
  A typed controller route as stored under `manifest.custom.ash_typescript.routes`,
  keyed by `{source_module, name}`. `controller_module` is the generated
  Phoenix controller (`AshTypescript.TypedController.Info.typed_controller_module_name!/1`), which codegen
  uses to join router entries. `client_input_names` resolves query and
  body keys, and `path_input_names` resolves router path segment names.
  `method` is the DSL verb (`:get` when the route names none); codegen uses the
  router's verb where they differ, and warns.
  """

  alias AshTypescript.Manifest.RouteArgument

  @type t :: %__MODULE__{
          source_module: module(),
          controller_module: module(),
          name: atom(),
          method: :get | :post | :patch | :put | :delete,
          inputs: [RouteArgument.t()],
          client_input_names: %{String.t() => atom()},
          path_input_names: %{String.t() => atom()},
          returns: Ash.Info.Manifest.Type.t() | nil,
          zod_schema_name: String.t() | nil,
          valibot_schema_name: String.t() | nil
        }

  defstruct [
    :source_module,
    :controller_module,
    :name,
    :returns,
    method: :get,
    zod_schema_name: nil,
    valibot_schema_name: nil,
    inputs: [],
    client_input_names: %{},
    path_input_names: %{}
  ]
end
