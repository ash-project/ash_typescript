# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Test.ControllerResourceMismatchRouter do
  @moduledoc """
  Test router that disagrees with the `AshTypescript.Test.Session` DSL: `:login`
  (declared `post`) is mounted with `get`, `:profile` (`route :profile`, so
  `:get`) with `post`, and the other routes aren't mounted. Codegen warns about
  each.
  """
  use Phoenix.Router

  scope "/" do
    get("/auth/login", AshTypescript.Test.SessionController, :login)
    post("/profile", AshTypescript.Test.SessionController, :profile)
  end
end
