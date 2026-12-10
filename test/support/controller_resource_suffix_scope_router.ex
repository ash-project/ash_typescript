# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Test.ControllerResourceSuffixScopeRouter do
  @moduledoc """
  Test router where a controller action is mounted under two scopes whose `as:`
  names end alike (`:admin`, `:superadmin`): each mount keeps its whole prefix.
  """
  use Phoenix.Router

  scope "/admin", as: :admin do
    post("/auth/login", AshTypescript.Test.SessionController, :login)
  end

  scope "/superadmin", as: :superadmin do
    post("/auth/login", AshTypescript.Test.SessionController, :login)
  end
end
