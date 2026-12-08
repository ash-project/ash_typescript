# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

# Route helpers built from the router's paths: params whose names share a
# prefix, glob segments, several verbs for one action, and names two routes
# would both generate.

defmodule AshTypescript.TypedController.RoutePathsTest.MemberSession do
  @moduledoc false
  use AshTypescript.TypedController

  typed_controller do
    module_name AshTypescript.TypedController.RoutePathsTest.MemberController

    get :member do
      run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "OK") end
      argument :team, :string, allow_nil?: false
      argument :team_member, :string, allow_nil?: false
    end
  end
end

defmodule AshTypescript.TypedController.RoutePathsTest.MemberRouter do
  @moduledoc false
  use Phoenix.Router

  get "/teams/:team/members/:team_member",
      AshTypescript.TypedController.RoutePathsTest.MemberController,
      :member
end

defmodule AshTypescript.TypedController.RoutePathsTest.VersionSession do
  @moduledoc false
  use AshTypescript.TypedController

  typed_controller do
    module_name AshTypescript.TypedController.RoutePathsTest.VersionController

    get :versioned_file do
      run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "OK") end
      argument :version, :string, allow_nil?: false
    end
  end
end

# A param inside a segment, after a prefix.
defmodule AshTypescript.TypedController.RoutePathsTest.VersionRouter do
  @moduledoc false
  use Phoenix.Router

  get "/files/v:version",
      AshTypescript.TypedController.RoutePathsTest.VersionController,
      :versioned_file
end

defmodule AshTypescript.TypedController.RoutePathsTest.FilesSession do
  @moduledoc false
  use AshTypescript.TypedController

  typed_controller do
    module_name AshTypescript.TypedController.RoutePathsTest.FilesController

    get :file do
      run fn conn, params -> Plug.Conn.send_resp(conn, 200, inspect(params.path)) end
      argument :path, {:array, :string}, allow_nil?: false
    end
  end
end

defmodule AshTypescript.TypedController.RoutePathsTest.ScalarGlobSession do
  @moduledoc false
  use AshTypescript.TypedController

  typed_controller do
    module_name AshTypescript.TypedController.RoutePathsTest.ScalarGlobController

    get :file do
      run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "OK") end
      argument :path, :string, allow_nil?: false
    end
  end
end

defmodule AshTypescript.TypedController.RoutePathsTest.BareGlobSession do
  @moduledoc false
  use AshTypescript.TypedController

  typed_controller do
    module_name AshTypescript.TypedController.RoutePathsTest.BareGlobController

    get :file do
      run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "OK") end
    end
  end
end

defmodule AshTypescript.TypedController.RoutePathsTest.FilesRouter do
  @moduledoc false
  use Phoenix.Router

  get "/files/*path", AshTypescript.TypedController.RoutePathsTest.FilesController, :file
end

defmodule AshTypescript.TypedController.RoutePathsTest.ScalarGlobRouter do
  @moduledoc false
  use Phoenix.Router

  get "/files/*path", AshTypescript.TypedController.RoutePathsTest.ScalarGlobController, :file
end

defmodule AshTypescript.TypedController.RoutePathsTest.BareGlobRouter do
  @moduledoc false
  use Phoenix.Router

  get "/files/*path", AshTypescript.TypedController.RoutePathsTest.BareGlobController, :file
end

defmodule AshTypescript.TypedController.RoutePathsTest.PatchItemsSession do
  @moduledoc false
  use AshTypescript.TypedController

  typed_controller do
    module_name AshTypescript.TypedController.RoutePathsTest.PatchItemsController

    patch :update do
      run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "OK") end
      argument :id, :string, allow_nil?: false
    end
  end
end

defmodule AshTypescript.TypedController.RoutePathsTest.PutItemsSession do
  @moduledoc false
  use AshTypescript.TypedController

  typed_controller do
    module_name AshTypescript.TypedController.RoutePathsTest.PutItemsController

    put :update do
      run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "OK") end
      argument :id, :string, allow_nil?: false
    end
  end
end

# What `resources "/items", ItemsController, only: [:update]` mounts: PATCH and
# PUT on one path, with one helper.
defmodule AshTypescript.TypedController.RoutePathsTest.ItemsRouter do
  @moduledoc false
  use Phoenix.Router

  alias AshTypescript.TypedController.RoutePathsTest, as: T

  resources("/items", T.PatchItemsController, only: [:update])
  resources("/other_items", T.PutItemsController, only: [:update])
end

defmodule AshTypescript.TypedController.RoutePathsTest.ListSession do
  @moduledoc false
  use AshTypescript.TypedController

  typed_controller do
    module_name AshTypescript.TypedController.RoutePathsTest.ListController

    get :index do
      run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "OK") end
    end
  end
end

defmodule AshTypescript.TypedController.RoutePathsTest.DuplicateMountRouter do
  @moduledoc false
  use Phoenix.Router

  get "/lists", AshTypescript.TypedController.RoutePathsTest.ListController, :index
  get "/all_lists", AshTypescript.TypedController.RoutePathsTest.ListController, :index
end

defmodule AshTypescript.TypedController.RoutePathsTest.ListingSession do
  @moduledoc false
  use AshTypescript.TypedController

  typed_controller do
    module_name AshTypescript.TypedController.RoutePathsTest.ListingController

    get :listing do
      run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "OK") end
      argument :ids, {:array, :string}, allow_nil?: false
      argument :limit, :integer, default: 10
      argument :tags, {:array, :string}
    end
  end
end

defmodule AshTypescript.TypedController.RoutePathsTest do
  use ExUnit.Case, async: false

  alias AshTypescript.Test.{CodegenTestHelper, InlineManifest}
  alias AshTypescript.TypedController.RoutePathsTest, as: Fixtures

  @moduletag :ash_typescript

  # {:ok, routes_ts} or {:error, message} (a thrown codegen error or a raise).
  defp routes_ts(controllers, router) do
    manifest = InlineManifest.build!(typed_controllers: controllers)

    try do
      {:ok,
       AshTypescript.with_manifest(manifest, fn ->
         CodegenTestHelper.generate_controller_content(router: router)
       end)}
    rescue
      e -> {:error, Exception.message(e)}
    catch
      {:error, message} -> {:error, message}
    end
  end

  defp helper(ts, name) do
    [helper] = Regex.run(~r/export (?:async )?function #{name}\(.*?\n\}\n/s, ts)
    helper
  end

  describe "path params" do
    test "a param whose name extends another param's is interpolated whole" do
      assert {:ok, ts} = routes_ts([Fixtures.MemberSession], Fixtures.MemberRouter)

      assert helper(ts, "memberPath") =~
               ~s[return `/teams/${pathSegment("team", path.team)}] <>
                 ~s[/members/${pathSegment("teamMember", path.teamMember)}`;]
    end

    # "", "." and ".." as a whole segment change the request path (URL
    # parsing removes dot segments, %2E and %2E%2E included, and Plug drops
    # empty ones), so the helper refuses them; anything else is encoded.
    test "a whole-segment param goes through the generated pathSegment" do
      assert {:ok, ts} = routes_ts([Fixtures.MemberSession], Fixtures.MemberRouter)

      assert helper(ts, "pathSegment") ==
               "export function pathSegment(name: string, value: string | number | boolean): string {\n" <>
                 "  const segment = String(value);\n" <>
                 ~s[  if (segment === "" || segment === "." || segment === "..")\n] <>
                 ~s[    throw new TypeError(`Path param ${name} can't be ${JSON.stringify(segment)}: ] <>
                 ~s[it would change the request path`);\n] <>
                 "  return encodeURIComponent(segment);\n}\n"
    end

    test "the helper is generated under typed_controller_mode :paths_only too" do
      previous = Application.get_env(:ash_typescript, :typed_controller_mode)
      Application.put_env(:ash_typescript, :typed_controller_mode, :paths_only)

      try do
        assert {:ok, ts} = routes_ts([Fixtures.MemberSession], Fixtures.MemberRouter)
        assert ts =~ "export function pathSegment("
      after
        if previous,
          do: Application.put_env(:ash_typescript, :typed_controller_mode, previous),
          else: Application.delete_env(:ash_typescript, :typed_controller_mode)
      end
    end

    test "a param after a prefix in its segment keeps encodeURIComponent, and no helper is generated" do
      assert {:ok, ts} = routes_ts([Fixtures.VersionSession], Fixtures.VersionRouter)

      assert helper(ts, "versionedFilePath") =~
               "return `/files/v${encodeURIComponent(path.version)}`;"

      refute ts =~ "pathSegment"
    end
  end

  describe "glob segments" do
    test "a glob param takes the segments as an array, each encoded, joined with /" do
      assert {:ok, ts} = routes_ts([Fixtures.FilesSession], Fixtures.FilesRouter)

      assert helper(ts, "filePath") ==
               "export function filePath(path: { path: Array<string> }): string {\n" <>
                 ~s[  return `/files/${path.path.map((segment) => pathSegment("path", segment)).join("/")}`;\n}\n]

      assert ts =~ "export function pathSegment("
    end

    test "a glob param's argument must be an array of strings" do
      assert {:error, message} =
               routes_ts([Fixtures.ScalarGlobSession], Fixtures.ScalarGlobRouter)

      assert message == """
             Route :file has the glob segment *path in its path "/files/*path", so its \
             argument :path takes the path's segments and must be {:array, :string}.
             """
    end

    test "a missing glob argument is suggested as an array of strings" do
      assert {:error, message} = routes_ts([Fixtures.BareGlobSession], Fixtures.BareGlobRouter)

      assert message =~ "    argument :path, {:array, :string}, allow_nil?: false\n"
    end

    test "the handler gets the segments Phoenix matched" do
      manifest = InlineManifest.build!(typed_controllers: [Fixtures.FilesSession])

      conn =
        Plug.Test.conn(:get, "/files/a%20b/c")
        |> Map.put(:path_params, %{"path" => ["a b", "c"]})
        |> Plug.Conn.fetch_query_params()

      conn =
        AshTypescript.with_manifest(manifest, fn ->
          AshTypescript.TypedController.RequestHandler.handle(
            conn,
            Fixtures.FilesSession,
            :file,
            conn.path_params
          )
        end)

      assert {conn.status, conn.resp_body} == {200, ~s(["a b", "c"])}
    end
  end

  describe "several router entries for one route" do
    test "PATCH and PUT on one path give one helper with the DSL verb" do
      for {session, router, verb} <- [
            {Fixtures.PatchItemsSession, Fixtures.ItemsRouter, "PATCH"},
            {Fixtures.PutItemsSession, Fixtures.PutItemsRouter, "PUT"}
          ] do
        assert {:ok, ts} = routes_ts([session], router)

        assert [_] = Regex.scan(~r/export function updatePath\(/, ts)
        assert helper(ts, "update") =~ ~s(, "#{verb}", "update", )
      end
    end

    test "a route mounted twice under one helper name names route-level as:" do
      assert {:error, message} = routes_ts([Fixtures.ListSession], Fixtures.DuplicateMountRouter)

      assert message == """
             Controller AshTypescript.TypedController.RoutePathsTest.ListController action \
             :index is mounted at several paths with the same Phoenix helper name:

                 - GET /lists
                 - GET /all_lists

             Give each mount its own helper name, with an `as:` option on the route or on \
             its scope:

                 get "/lists", AshTypescript.TypedController.RoutePathsTest.ListController, :index, as: :first
                 scope "/second", as: :second do
                   get "/all_lists", AshTypescript.TypedController.RoutePathsTest.ListController, :index
                 end
             """
    end
  end

  describe "query strings" do
    setup do
      assert {:ok, ts} = routes_ts([Fixtures.ListingSession], nil)
      %{helper: helper(ts, "listingPath")}
    end

    test "an empty array is sent as a bare name=", %{helper: helper} do
      assert helper =~
               ~s|  if (query.ids.length === 0) searchParams.set("ids", ""); | <>
                 ~s|else query.ids.forEach((v) => searchParams.append("ids[]", String(v)));\n|

      assert helper =~
               ~s|  if (query?.tags !== undefined && query?.tags !== null) { | <>
                 ~s|if (query.tags.length === 0) searchParams.set("tags", ""); | <>
                 ~s|else query.tags.forEach((v) => searchParams.append("tags[]", String(v))); }\n|
    end

    test "a defaulted nilable argument can't be null, which can't be told from omitted",
         %{helper: helper} do
      assert helper =~
               "query: { ids: Array<string>; limit?: number | undefined; " <>
                 "tags?: Array<string> | null | undefined }"
    end
  end
end
