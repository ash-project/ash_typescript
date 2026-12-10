# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.TypedController.RouteNamesTest.AlphaSession do
  use AshTypescript.TypedController

  typed_controller do
    module_name AshTypescript.TypedController.RouteNamesTest.AlphaController

    get :index do
      run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "alpha") end
    end

    post :rename do
      run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "alpha") end
      argument :name, :string
    end
  end
end

defmodule AshTypescript.TypedController.RouteNamesTest.BetaSession do
  use AshTypescript.TypedController

  typed_controller do
    module_name AshTypescript.TypedController.RouteNamesTest.BetaController

    get :index do
      run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "beta") end
    end

    post :rename do
      run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "beta") end
      argument :name, :string
    end
  end
end

defmodule AshTypescript.TypedController.RouteNamesTest.SharedScopeRouter do
  use Phoenix.Router

  get "/alpha", AshTypescript.TypedController.RouteNamesTest.AlphaController, :index
  post("/alpha/rename", AshTypescript.TypedController.RouteNamesTest.AlphaController, :rename)
  get "/beta", AshTypescript.TypedController.RouteNamesTest.BetaController, :index
  post("/beta/rename", AshTypescript.TypedController.RouteNamesTest.BetaController, :rename)
end

defmodule AshTypescript.TypedController.RouteNamesTest.SchemaClashSession do
  use AshTypescript.TypedController

  typed_controller do
    module_name AshTypescript.TypedController.RouteNamesTest.SchemaClashController

    post :execute_typed_controller_request do
      run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "OK") end
    end
  end
end

defmodule AshTypescript.TypedController.RouteNamesTest.ReservedVerbSession do
  use AshTypescript.TypedController

  # A GET without `returns` has no fetch function, so the manifest accepts
  # the name; the router's DELETE gives it one.
  typed_controller do
    module_name AshTypescript.TypedController.RouteNamesTest.ReservedVerbController

    get :delete do
      run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "OK") end
      argument :id, :string, allow_nil?: false
    end
  end
end

defmodule AshTypescript.TypedController.RouteNamesTest.ReservedVerbRouter do
  use Phoenix.Router

  delete(
    "/items/:id",
    AshTypescript.TypedController.RouteNamesTest.ReservedVerbController,
    :delete
  )
end

defmodule AshTypescript.TypedController.RouteNamesTest do
  use ExUnit.Case, async: false

  alias AshTypescript.Test.{CodegenTestHelper, InlineManifest}
  alias AshTypescript.TypedController.RouteNamesTest, as: Fixtures

  @moduletag :ash_typescript

  # {:ok, routes_ts} or {:error, message} (a thrown codegen error).
  defp routes_ts(controllers, router) do
    manifest = InlineManifest.build!(typed_controllers: controllers)

    try do
      {:ok,
       AshTypescript.with_manifest(manifest, fn ->
         CodegenTestHelper.generate_controller_content(router: router)
       end)}
    catch
      {:error, message} -> {:error, message}
    end
  end

  describe "routes of different controllers" do
    test "that generate the same names are a codegen error" do
      assert routes_ts([Fixtures.AlphaSession, Fixtures.BetaSession], Fixtures.SharedScopeRouter) ==
               {:error,
                """
                Typed controller routes generate the same TypeScript names:
                  - RenameInput: AshTypescript.TypedController.RouteNamesTest.AlphaSession :rename, AshTypescript.TypedController.RouteNamesTest.BetaSession :rename
                  - indexPath: AshTypescript.TypedController.RouteNamesTest.AlphaSession :index, AshTypescript.TypedController.RouteNamesTest.BetaSession :index
                  - rename: AshTypescript.TypedController.RouteNamesTest.AlphaSession :rename, AshTypescript.TypedController.RouteNamesTest.BetaSession :rename
                  - renamePath: AshTypescript.TypedController.RouteNamesTest.AlphaSession :rename, AshTypescript.TypedController.RouteNamesTest.BetaSession :rename
                  - renameValibotSchema: AshTypescript.TypedController.RouteNamesTest.AlphaSession :rename, AshTypescript.TypedController.RouteNamesTest.BetaSession :rename
                  - renameZodSchema: AshTypescript.TypedController.RouteNamesTest.AlphaSession :rename, AshTypescript.TypedController.RouteNamesTest.BetaSession :rename

                A route's names come from its name, and the routes file declares each name \
                once: rename one of the routes.
                """}
    end
  end

  describe "a fetch function the router's verb gives" do
    test "named by a reserved word is a codegen error" do
      {result, _stderr} =
        ExUnit.CaptureIO.with_io(:stderr, fn ->
          routes_ts([Fixtures.ReservedVerbSession], Fixtures.ReservedVerbRouter)
        end)

      assert result ==
               {:error,
                """
                Typed controller routes get a fetch function from the router's verb whose name is a JavaScript reserved word:
                  - AshTypescript.TypedController.RouteNamesTest.ReservedVerbSession :delete: delete (DELETE)

                Rename the routes.
                """}
    end
  end

  describe "a generated file" do
    test "that declares a name twice is a codegen error" do
      manifest = InlineManifest.build!(typed_controllers: [Fixtures.SchemaClashSession])

      assert {:error, message} =
               ExUnit.CaptureIO.with_io(:stderr, fn ->
                 CodegenTestHelper.generate_files(:ash_typescript, manifest: manifest)
               end)
               |> elem(0)

      assert message =~
               ~r/^\S*generated_routes\.ts declares these names more than once:\n  - executeTypedControllerRequest\n/
    end
  end
end
