# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Test.ControllerResourceSingleAsRouter do
  @moduledoc """
  Test router where a controller action is mounted twice and only one of the
  scopes has an `as:` option: the other mount's helpers get no prefix.
  """
  use Phoenix.Router

  scope "/admin", as: :admin do
    post("/auth/login", AshTypescript.Test.SessionController, :login)
  end

  scope "/" do
    post("/auth/login", AshTypescript.Test.SessionController, :login)
  end
end
