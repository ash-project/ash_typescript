# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.TypedController.CodegenTest do
  use ExUnit.Case

  alias AshTypescript.Test.CodegenTestHelper

  @moduletag :ash_typescript

  # Snapshot the global config this module mutates so it cannot leak into
  # later test modules.
  setup_all do
    AshTypescript.Test.TestHelpers.restore_application_env_on_exit([
      :generate_valibot_schemas,
      :generate_zod_schemas,
      :router,
      :typed_controller_after_request_hook,
      :typed_controller_before_request_hook,
      :typed_controller_hook_context_type,
      :typed_controller_import_into_generated,
      :typed_controller_mode,
      :typed_controller_path_params_style
    ])
  end

  defp route_error(fun) do
    assert {:error, message} = catch_throw(fun.())
    message
  end

  setup_all do
    {:ok, files} = CodegenTestHelper.generate_files()
    typescript = CodegenTestHelper.routes_content(files)
    %{typescript: typescript, files: files}
  end

  describe "multi-mount code generation" do
    setup do
      typescript =
        CodegenTestHelper.generate_controller_content(
          router: AshTypescript.Test.ControllerResourceMultiMountRouter
        )

      %{typescript: typescript}
    end

    test "generates prefixed path helpers for each scope", %{typescript: typescript} do
      assert String.contains?(typescript, "export function adminAuthPath(")
      assert String.contains?(typescript, "export function appAuthPath(")
    end

    test "generates prefixed action functions for each scope", %{typescript: typescript} do
      assert String.contains?(typescript, "export async function adminLogin(")
      assert String.contains?(typescript, "export async function appLogin(")
    end

    test "generates prefixed input types for each scope", %{typescript: typescript} do
      assert String.contains?(typescript, "export type AdminLoginInput = {")
      assert String.contains?(typescript, "export type AppLoginInput = {")
    end

    test "GET fetch functions pass path and query params through to the path helper", %{
      typescript: typescript
    } do
      # :user_id is a path param at the admin mount only
      assert String.contains?(
               typescript,
               "export async function adminProfile(path: { userId: string }, " <>
                 "query?: { bio?: string | null | undefined }, config?: TypedControllerConfig): " <>
                 "Promise<TypedControllerResponse<AdminProfileResult>> {\n" <>
                 "  return executeTypedControllerRequest(adminProfilePath(path, query), "
             )

      assert String.contains?(
               typescript,
               "executeTypedControllerRequest(appProfilePath(query), "
             )
    end

    test "generates prefixed PATCH functions for each scope", %{typescript: typescript} do
      assert String.contains?(typescript, "export async function adminUpdateProvider(")
      assert String.contains?(typescript, "export async function appUpdateProvider(")
    end

    test "generates prefixed input types for PATCH routes", %{typescript: typescript} do
      assert String.contains?(typescript, "export type AdminUpdateProviderInput = {")
      assert String.contains?(typescript, "export type AppUpdateProviderInput = {")
    end

    test "generates prefixed path helpers for mutation routes", %{typescript: typescript} do
      assert String.contains?(typescript, "export function adminLoginPath(")
      assert String.contains?(typescript, "export function appLoginPath(")
      assert String.contains?(typescript, "export function adminLogoutPath(")
      assert String.contains?(typescript, "export function appLogoutPath(")
    end

    test "does not generate unprefixed helpers when multi-mounted", %{typescript: typescript} do
      refute Regex.match?(~r/function authPath\(/, typescript)
      refute Regex.match?(~r/function login\(/, typescript)
    end
  end

  describe "multi-mount with as: on one mount" do
    test "names the other mount's helpers without a prefix" do
      typescript =
        CodegenTestHelper.generate_controller_content(
          router: AshTypescript.Test.ControllerResourceSingleAsRouter
        )

      assert typescript =~ "export function loginPath("
      assert typescript =~ "export async function login("
      assert typescript =~ "export type LoginInput = {"
      assert typescript =~ "export function adminLoginPath("
      assert typescript =~ "export async function adminLogin("
      assert typescript =~ "export type AdminLoginInput = {"
      refute typescript =~ ~r/(function|type) _/
    end

    test "names the other mount's helpers without a prefix under the snake_case formatter" do
      manifest =
        AshTypescript.Manifest.redecorate(AshTypescript.manifest(), output_formatter: :snake_case)

      typescript =
        AshTypescript.with_manifest(manifest, fn ->
          CodegenTestHelper.generate_controller_content(
            router: AshTypescript.Test.ControllerResourceSingleAsRouter
          )
        end)

      assert typescript =~ "export function login_path("
      assert typescript =~ "export async function login("
      assert typescript =~ "export function admin_login_path("
      refute typescript =~ ~r/function _/
    end
  end

  describe "multi-mount with as: names that end alike" do
    test "prefixes each mount's helpers with its whole scope name" do
      typescript =
        CodegenTestHelper.generate_controller_content(
          router: AshTypescript.Test.ControllerResourceSuffixScopeRouter
        )

      assert typescript =~ "export function adminLoginPath("
      assert typescript =~ "export async function adminLogin("
      assert typescript =~ "export function superadminLoginPath("
      assert typescript =~ "export async function superadminLogin("
      refute typescript =~ "export function loginPath("
      refute typescript =~ "superLogin"
    end
  end

  describe "route warnings" do
    alias AshTypescript.TypedController.Codegen
    alias AshTypescript.TypedController.Codegen.RouteConfigCollector

    @mismatch_router AshTypescript.Test.ControllerResourceMismatchRouter

    defp route_warnings(router) do
      router
      |> Codegen.resolve_route_infos(RouteConfigCollector.manifest_routes_config())
      |> Codegen.route_warnings(router)
    end

    test "warns when the router mounts a route with another verb" do
      warnings = route_warnings(@mismatch_router)

      assert warnings =~ "⚠️  Typed controller routes that don't match the router:\n\n"

      assert warnings =~
               "   • Route :login of AshTypescript.Test.Session is declared POST but " <>
                 "AshTypescript.Test.ControllerResourceMismatchRouter mounts it as GET at " <>
                 "/auth/login: the generated code follows the router. Make them agree.\n"
    end

    test "a defaulted route :x mounted with post warns" do
      assert route_warnings(@mismatch_router) =~
               "   • Route :profile of AshTypescript.Test.Session is declared GET but " <>
                 "AshTypescript.Test.ControllerResourceMismatchRouter mounts it as POST at " <>
                 "/profile: the generated code follows the router. Make them agree.\n"
    end

    test "warns for a route the router doesn't mount" do
      assert route_warnings(@mismatch_router) =~
               "   • Route :auth of AshTypescript.Test.Session is not mounted by " <>
                 "AshTypescript.Test.ControllerResourceMismatchRouter: its helpers are " <>
                 ~s{generated with an empty path ("").\n}
    end

    test "a multi-mounted route that agrees with the DSL doesn't warn" do
      warnings = route_warnings(AshTypescript.Test.ControllerResourceSingleAsRouter)

      refute warnings =~ "Route :login"
      assert warnings =~ "Route :auth of AshTypescript.Test.Session is not mounted"
    end

    test "one warning when no router is configured" do
      expected =
        "⚠️  No router is configured (config :ash_typescript, router: MyAppWeb.Router), " <>
          ~s{so every typed controller route helper is generated with an empty path ("").}

      assert route_warnings(nil) == expected
      # A module that isn't a Phoenix router counts as no router
      assert route_warnings(AshTypescript.Test.Session) == expected
    end

    test "no warning when router and DSL agree" do
      assert route_warnings(AshTypescript.Test.ControllerResourceTestRouter) == nil
      assert route_warnings(AshTypescript.Test.ControllerResourceMultiMountRouter) == nil
    end

    test "no warning without typed controller routes" do
      assert Codegen.route_warnings([], nil) == nil
    end

    test "codegen prints the route warnings to stderr" do
      Application.put_env(:ash_typescript, :router, @mismatch_router)

      stderr =
        ExUnit.CaptureIO.capture_io(:stderr, fn ->
          assert {:ok, _files} = AshTypescript.Codegen.Orchestrator.generate(:ash_typescript)
        end)

      assert stderr =~ "⚠️  Typed controller routes that don't match the router:\n"
      assert stderr =~ "Route :login of AshTypescript.Test.Session is declared POST"
    after
      Application.put_env(
        :ash_typescript,
        :router,
        AshTypescript.Test.ControllerResourceTestRouter
      )
    end
  end

  describe "custom imports" do
    # Route types use import_into_generated modules in types only: imported as
    # types, so the routes file never loads them at runtime.
    @custom_types_import ~s{import type * as CustomTypes from "./customTypes";}
    @route_hooks_import ~s{import * as RouteHooks from "./routeHooks";}

    defp routes_file(env) do
      originals =
        Map.new(env, fn {key, _} -> {key, Application.fetch_env(:ash_typescript, key)} end)

      Enum.each(env, fn {key, value} -> Application.put_env(:ash_typescript, key, value) end)

      try do
        CodegenTestHelper.generate_controller_content(
          router: AshTypescript.Test.ControllerResourceTestRouter,
          output_file: "test/ts/generated_routes.ts"
        )
      after
        Enum.each(originals, fn
          {key, {:ok, value}} -> Application.put_env(:ash_typescript, key, value)
          {key, :error} -> Application.delete_env(:ash_typescript, key)
        end)
      end
    end

    test "the routes file imports import_into_generated modules" do
      typescript = routes_file([])

      assert typescript =~ @custom_types_import
      refute typescript =~ ~s{import * as CustomTypes}
      assert typescript =~ @route_hooks_import

      assert typescript =~
               "export function scoreLookupPath(query?: { score?: CustomTypes.PriorityScore | null | undefined })"
    end

    test "a paths_only routes file imports them too" do
      typescript = routes_file(typed_controller_mode: :paths_only)

      assert typescript =~ @custom_types_import
      assert typescript =~ @route_hooks_import
      assert typescript =~ "export type ScoreLookupResult = {score: CustomTypes.PriorityScore};"
    end

    test "an import_into_generated name the routes file declares fails codegen" do
      original = Application.get_env(:ash_typescript, :import_into_generated)

      Application.put_env(
        :ash_typescript,
        :import_into_generated,
        original ++ [%{import_name: "LoginResult", file: "./test/ts/customTypes.ts"}]
      )

      try do
        assert {:error, message} = CodegenTestHelper.generate_files()

        assert message =~
                 "#{AshTypescript.routes_output_file()} imports names that it also imports " <>
                   "from #{AshTypescript.types_output_file()} or declares:\n" <>
                   ~s{  - LoginResult (imported from "./customTypes")}
      after
        Application.put_env(:ash_typescript, :import_into_generated, original)
      end
    end

    test "an import named in both lists is imported once, from the typed controller entry" do
      typescript =
        routes_file(
          typed_controller_import_into_generated: [
            %{import_name: "CustomTypes", file: "./test/ts/routeTypes.ts"}
          ]
        )

      assert typescript =~ ~s{import * as CustomTypes from "./routeTypes";}
      refute typescript =~ ~s{import type * as CustomTypes}
    end
  end

  describe "ambiguous mount error" do
    test "raises when router has duplicate mounts without as: options" do
      assert route_error(fn ->
               CodegenTestHelper.generate_controller_content(
                 router: AshTypescript.Test.ControllerResourceAmbiguousRouter
               )
             end) =~ ~r/is mounted at several paths with the same Phoenix helper name/
    end
  end

  describe "GET route path helpers" do
    test "generates non-empty TypeScript output", %{typescript: typescript} do
      assert typescript != ""
      assert String.contains?(typescript, "// This file is auto-generated by AshTypescript")
    end

    test "generates path helper for auth route", %{typescript: typescript} do
      assert String.contains?(typescript, "export function authPath(")
      assert String.contains?(typescript, "return \"/auth\"")
    end

    test "generates path helper for provider_page route with path param and query param", %{
      typescript: typescript
    } do
      assert String.contains?(typescript, "export function providerPagePath(")
      assert String.contains?(typescript, "path: { provider: string }")
      assert String.contains?(typescript, "query?: { tab?: string | null | undefined }")
    end

    test "GET path helper with path params uses path object in URL template", %{
      typescript: typescript
    } do
      [_, after_provider_page] =
        String.split(typescript, "export function providerPagePath(", parts: 2)

      [provider_page_body | _] = String.split(after_provider_page, "\n}\n", parts: 2)
      assert String.contains?(provider_page_body, "${pathSegment(\"provider\", path.provider)}")
    end

    # Regression: path-param values must be encoded so a value
    # cannot alter URL structure. Without encoding, a "/"-prefixed value on a
    # leading-param route ("/:slug") forms a protocol-relative URL that redirects
    # the request — and its credentialed headers — to another host (CVE-3215).
    test "path helper and action encode every path param", %{
      typescript: typescript
    } do
      # Raw interpolation of a path param must never appear anywhere.
      refute String.contains?(typescript, "${path.provider}")
      assert String.contains?(typescript, "${pathSegment(\"provider\", path.provider)}")

      # Both the GET path helper and the mutation action function must encode.
      for anchor <- ["export function providerPagePath(", "export async function updateProvider("] do
        [_, after_anchor] = String.split(typescript, anchor, parts: 2)
        [body | _] = String.split(after_anchor, "\n}\n", parts: 2)
        assert String.contains?(body, "${pathSegment(\"provider\", path.provider)}")
        refute String.contains?(body, "${path.provider}")
      end
    end

    test "generates path helper for search route with required query param", %{
      typescript: typescript
    } do
      assert String.contains?(typescript, "export function searchPath(")

      assert String.contains?(
               typescript,
               "query: { q: string; page?: number | null | undefined; tags?: Array<string> | null | undefined }"
             )
    end

    test "array query params append one name[] pair per element", %{typescript: typescript} do
      # String(array) would comma-join the whole list into a single value, which
      # Plug's query parser cannot rebuild into a list
      assert String.contains?(
               typescript,
               ~s|query.tags.forEach((v) => searchParams.append("tags[]", String(v)))|
             )
    end

    test "optional query params are skipped when explicitly null", %{typescript: typescript} do
      # Without the null guard, `String(null)` would send the literal "null"
      assert String.contains?(
               typescript,
               ~s|if (query?.page !== undefined && query?.page !== null)|
             )
    end

    test "generates URLSearchParams for GET routes with query params", %{typescript: typescript} do
      assert String.contains?(typescript, "new URLSearchParams()")
      assert String.contains?(typescript, "searchParams.set(")
      assert String.contains?(typescript, "searchParams.toString()")
    end

    test "GET path helpers do not generate async functions", %{typescript: typescript} do
      for path_fn <- ["authPath()", "providerPagePath(", "searchPath("] do
        assert String.contains?(typescript, "export function #{path_fn}")
        refute String.contains?(typescript, "export async function #{path_fn}")
      end
    end

    test "GET routes without returns get no fetch function", %{typescript: typescript} do
      refute String.contains?(typescript, "export async function auth(")
      refute String.contains?(typescript, "export async function providerPage(")
    end

    test "generates JSDoc for path helpers", %{typescript: typescript} do
      assert String.contains?(typescript, "Path helper for /auth")
      assert String.contains?(typescript, "Path helper for /auth/providers/:provider")
    end
  end

  describe "POST route action functions" do
    test "generates typed input type for login action", %{typescript: typescript} do
      assert String.contains?(typescript, "export type LoginInput = {")
      assert String.contains?(typescript, "code: string;")
      assert String.contains?(typescript, "rememberMe?: boolean | null | undefined;")
    end

    test "generates async function for login with input param", %{typescript: typescript} do
      assert String.contains?(typescript, "export async function login(")
      assert String.contains?(typescript, "input: LoginInput")
      assert String.contains?(typescript, "Promise<Response>")
    end

    test "login function sends POST with JSON body via helper", %{typescript: typescript} do
      assert String.contains?(typescript, "\"POST\", \"login\", JSON.stringify(input)")
    end

    test "generates async function for logout without input param", %{typescript: typescript} do
      assert String.contains?(typescript, "export async function logout(")
      assert String.contains?(typescript, "config?: TypedControllerConfig")
      refute String.contains?(typescript, "LogoutInput")
    end

    test "logout function sends POST without body", %{typescript: typescript} do
      [_, after_logout] = String.split(typescript, "export async function logout(", parts: 2)
      [logout_body | _] = String.split(after_logout, "\n}\n", parts: 2)
      refute String.contains?(logout_body, "body:")
    end

    test "action functions accept TypedControllerConfig", %{typescript: typescript} do
      assert String.contains?(typescript, "config?: TypedControllerConfig")
    end

    test "generates JSDoc for action functions", %{typescript: typescript} do
      assert String.contains?(typescript, "POST /auth/login")
      assert String.contains?(typescript, "POST /auth/logout")
    end

    test "generates path helper alongside login action function", %{typescript: typescript} do
      assert String.contains?(typescript, "export function loginPath(")
      assert String.contains?(typescript, "return \"/auth/login\"")
    end

    test "generates path helper alongside logout action function", %{typescript: typescript} do
      assert String.contains?(typescript, "export function logoutPath(")
      assert String.contains?(typescript, "return \"/auth/logout\"")
    end
  end

  describe "route result types" do
    test "exports a plain object result type for map returns", %{typescript: typescript} do
      assert String.contains?(
               typescript,
               "export type LoginResult = {userId: UUID, rememberMe: boolean | null, " <>
                 "session: {expiresAt: UtcDateTime | null}};"
             )
    end

    test "maps NewType fields through typescript_field_names without selection metadata", %{
      typescript: typescript
    } do
      assert String.contains?(
               typescript,
               "export type UpdateProviderResult = {field1: string, isActive: boolean, line2: string | null};"
             )

      refute typescript =~ ~r/export type \w+Result = .*__type/
    end

    test "maps primitive returns directly", %{typescript: typescript} do
      assert String.contains?(typescript, "export type CreateTaskResult = number;")
    end

    test "maps a map without fields constraints to the untyped map type", %{
      typescript: typescript
    } do
      assert String.contains?(typescript, "export type ProfileResult = Record<string, any>;")
    end

    test "expands NewTypes not reachable from RPC, with inline enums and untyped nested maps",
         %{typescript: typescript} do
      assert String.contains?(
               typescript,
               "export type RegisterResult = {totalCount: number, " <>
                 ~s[status: "ok" | "pending", extra: Record<string, any> | null};]
             )
    end

    test "exports result types for GET routes", %{typescript: typescript} do
      assert String.contains?(
               typescript,
               "export type SearchResult = Array<{id: UUID, title: string | null, tagNames: Array<string>}>;"
             )
    end

    test "action functions of routes declaring returns resolve to a typed response", %{
      typescript: typescript
    } do
      assert String.contains?(
               typescript,
               "export async function login(input: LoginInput, config?: TypedControllerConfig): " <>
                 "Promise<TypedControllerResponse<LoginResult>> {"
             )

      assert String.contains?(
               typescript,
               "Promise<TypedControllerResponse<UpdateProviderResult>>"
             )
    end

    test "action functions of routes declaring returns request JSON", %{typescript: typescript} do
      assert String.contains?(
               typescript,
               ~s[return executeTypedControllerRequest("/auth/login", "POST", "login", ] <>
                 ~s[JSON.stringify(input), config, { Accept: "application/json" });]
             )
    end

    test "GET routes declaring returns get a fetch function built on the path helper", %{
      typescript: typescript
    } do
      assert String.contains?(
               typescript,
               "export async function search(query: { q: string; page?: number | null | undefined; " <>
                 "tags?: Array<string> | null | undefined }, config?: TypedControllerConfig): " <>
                 "Promise<TypedControllerResponse<SearchResult>> {\n" <>
                 ~s[  return executeTypedControllerRequest(searchPath(query), "GET", "search", ] <>
                 ~s[undefined, config, { Accept: "application/json" });]
             )

      # All-optional query args keep the query parameter optional
      assert String.contains?(
               typescript,
               "export async function profile(query?: { userId?: string | null | undefined; " <>
                 "bio?: string | null | undefined }, config?: TypedControllerConfig): " <>
                 "Promise<TypedControllerResponse<ProfileResult>> {"
             )

      assert String.contains?(typescript, " * GET /search\n")
    end

    test "routes without returns send no Accept header", %{typescript: typescript} do
      assert String.contains?(
               typescript,
               ~s[return executeTypedControllerRequest("/auth/logout", "POST", "logout", undefined, config);]
             )
    end

    test "helper sends Content-Type only with a body and merges default headers before config headers",
         %{typescript: typescript} do
      assert String.contains?(typescript, "defaultHeaders?: Record<string, string>,")

      assert typescript =~
               ~r/\.\.\.\(body !== undefined \? \{ "Content-Type": "application\/json" \} : \{\}\),\s+\.\.\.defaultHeaders,\s+\.\.\.processedConfig\.headers,/
    end

    test "routes without returns keep resolving to a plain Response", %{typescript: typescript} do
      assert String.contains?(
               typescript,
               "export async function logout(config?: TypedControllerConfig): Promise<Response> {"
             )

      refute String.contains?(typescript, "LogoutResult")
    end

    test "generates the TypedControllerResponse type discriminated on ok", %{
      typescript: typescript
    } do
      assert String.contains?(typescript, "export type TypedControllerResponse<T> =")

      assert String.contains?(
               typescript,
               ~s[(Omit<Response, "ok" | "json"> & { ok: true; json(): Promise<T> })]
             )

      assert String.contains?(
               typescript,
               ~s[(Omit<Response, "ok" | "json"> & { ok: false; json(): Promise<unknown> })]
             )
    end

    test "imports shared types referenced only by result types", %{typescript: typescript} do
      assert typescript =~ ~r/import type \{[^}]*\bUtcDateTime\b[^}]*\} from/
    end
  end

  describe "path param validation" do
    test "raises when path param has no matching DSL argument" do
      route_info = %{
        source_module: AshTypescript.Test.Session,
        controller: AshTypescript.Test.SessionController,
        route: %{
          name: :broken,
          method: :get,
          arguments: [],
          run: fn conn, _params -> conn end,
          description: nil,
          deprecated: nil
        },
        path: "/items/:id",
        method: :get,
        path_params: [:id],
        scope_prefix: nil
      }

      assert route_error(fn ->
               AshTypescript.TypedController.Codegen.validate_path_param_arguments!([route_info])
             end) =~ ~r/don't have matching DSL arguments/
    end
  end

  describe "path param allow_nil? validation" do
    defp make_route_info(opts) do
      route_name = Keyword.fetch!(opts, :name)
      arguments = Keyword.get(opts, :arguments, [])
      path_params = Keyword.get(opts, :path_params, [])
      path = Keyword.get(opts, :path, "/test")
      source_module = Keyword.get(opts, :source_module, AshTypescript.Test.Session)

      args =
        Enum.map(arguments, fn {name, type, arg_opts} ->
          %AshTypescript.TypedController.Dsl.RouteArgument{
            name: name,
            type: type,
            allow_nil?: Keyword.get(arg_opts, :allow_nil?, true)
          }
        end)

      %{
        source_module: source_module,
        controller: AshTypescript.Test.SessionController,
        route: %{
          name: route_name,
          method: :get,
          arguments: args,
          run: fn conn, _params -> conn end,
          description: nil,
          deprecated: nil
        },
        path: path,
        method: :get,
        path_params: path_params,
        scope_prefix: nil
      }
    end

    test "raises when single-mount path param has allow_nil?: true" do
      route_info =
        make_route_info(
          name: :show,
          arguments: [{:id, :string, []}],
          path: "/items/:id",
          path_params: [:id]
        )

      assert route_error(fn ->
               AshTypescript.TypedController.Codegen.validate_path_param_arguments!([route_info])
             end) =~ ~r/allow_nil\?: true.*can never be nil/s
    end

    test "raises when multi-mount path param is present at ALL mounts with allow_nil?: true" do
      base_opts = [
        name: :show,
        arguments: [{:id, :string, []}],
        path_params: [:id]
      ]

      mount1 = make_route_info([path: "/admin/items/:id", source_module: MyApp.Item] ++ base_opts)
      mount2 = make_route_info([path: "/app/items/:id", source_module: MyApp.Item] ++ base_opts)

      assert route_error(fn ->
               AshTypescript.TypedController.Codegen.validate_path_param_arguments!([
                 mount1,
                 mount2
               ])
             end) =~ ~r/allow_nil\?: true.*can never be nil/s
    end

    test "does not raise when multi-mount path param is only at SOME mounts with allow_nil?: true" do
      args = [{:id, :string, []}]

      mount_with_param =
        make_route_info(
          name: :show,
          arguments: args,
          path: "/items/:id",
          path_params: [:id],
          source_module: MyApp.Item
        )

      mount_without_param =
        make_route_info(
          name: :show,
          arguments: args,
          path: "/items",
          path_params: [],
          source_module: MyApp.Item
        )

      AshTypescript.TypedController.Codegen.validate_path_param_arguments!([
        mount_with_param,
        mount_without_param
      ])
    end

    test "does not raise when path param has allow_nil?: false" do
      route_info =
        make_route_info(
          name: :show,
          arguments: [{:id, :string, [allow_nil?: false]}],
          path: "/items/:id",
          path_params: [:id]
        )

      AshTypescript.TypedController.Codegen.validate_path_param_arguments!([route_info])
    end

    test "error message suggests setting allow_nil?: false" do
      route_info =
        make_route_info(
          name: :show,
          arguments: [{:id, :string, []}],
          path: "/items/:id",
          path_params: [:id]
        )

      assert route_error(fn ->
               AshTypescript.TypedController.Codegen.validate_path_param_arguments!([route_info])
             end) =~ ~r/allow_nil\?: false/
    end

    test "raises when multi-mount path param at SOME mounts has allow_nil?: false" do
      args = [{:id, :string, [allow_nil?: false]}]

      mount_with_param =
        make_route_info(
          name: :show,
          arguments: args,
          path: "/items/:id",
          path_params: [:id],
          source_module: MyApp.Item
        )

      mount_without_param =
        make_route_info(
          name: :show,
          arguments: args,
          path: "/items",
          path_params: [],
          source_module: MyApp.Item
        )

      assert route_error(fn ->
               AshTypescript.TypedController.Codegen.validate_path_param_arguments!([
                 mount_with_param,
                 mount_without_param
               ])
             end) =~ ~r/allow_nil\?: false.*will be nil at others/s
    end
  end

  describe "path param error suggestions" do
    test "a missing path argument present at every mount suggests allow_nil?: false" do
      admin = make_route_info(name: :show, path: "/admin/items/:id", path_params: [:id])
      app = make_route_info(name: :show, path: "/app/items/:id", path_params: [:id])

      message =
        route_error(fn ->
          AshTypescript.TypedController.Codegen.validate_path_param_arguments!([admin, app])
        end)

      assert message =~
               ~s{Route :show has path "/admin/items/:id" with path parameters :id that } <>
                 "don't have matching DSL arguments."

      assert message =~ "route :show do\n    argument :id, :string, allow_nil?: false\nend\n"
      refute message =~ "It is also mounted at"
    end

    test "a missing path argument present at some mounts suggests a nilable argument" do
      with_param = make_route_info(name: :show, path: "/items/:id", path_params: [:id])
      without_param = make_route_info(name: :show, path: "/items", path_params: [])

      message =
        route_error(fn ->
          AshTypescript.TypedController.Codegen.validate_path_param_arguments!([
            with_param,
            without_param
          ])
        end)

      assert message =~ ~s{Route :show has path "/items/:id" with path parameters :id }
      assert message =~ "route :show do\n    argument :id, :string\nend\n"
    end

    test "mounts missing different path arguments are each named with their own" do
      a = make_route_info(name: :show, path: "/a/:x", path_params: [:x])
      b = make_route_info(name: :show, path: "/b/:y", path_params: [:y])

      message =
        route_error(fn ->
          AshTypescript.TypedController.Codegen.validate_path_param_arguments!([a, b])
        end)

      assert message ==
               """
               Route :show has path "/a/:x" with path parameters :x that don't have \
               matching DSL arguments.
               It is also mounted at "/b/:y" with path parameters :y that don't have \
               matching DSL arguments.

               Add the missing arguments to the route definition:

               route :show do
                   argument :x, :string
                   argument :y, :string
               end
               """
    end

    test "allow_nil? suggestions render tuple types" do
      route_info =
        make_route_info(
          name: :show,
          arguments: [{:ids, {:array, :string}, []}],
          path: "/items/:ids",
          path_params: [:ids]
        )

      message =
        route_error(fn ->
          AshTypescript.TypedController.Codegen.validate_path_param_arguments!([route_info])
        end)

      assert message =~ "    argument :ids, {:array, :string}, allow_nil?: false\n"
    end

    test "allow_nil? suggestions render module types" do
      args = [{:id, AshTypescript.Test.Todo.PriorityScore, [allow_nil?: false]}]

      with_param =
        make_route_info(name: :show, arguments: args, path: "/items/:id", path_params: [:id])

      without_param = make_route_info(name: :show, arguments: args, path: "/items")

      message =
        route_error(fn ->
          AshTypescript.TypedController.Codegen.validate_path_param_arguments!([
            with_param,
            without_param
          ])
        end)

      assert message =~ "    argument :id, AshTypescript.Test.Todo.PriorityScore\n"
    end
  end

  describe "path param allow_nil? integration — always present error" do
    test "raises when :tab is always a path param but has allow_nil?: true" do
      assert route_error(fn ->
               CodegenTestHelper.generate_controller_content(
                 router: AshTypescript.Test.AllowNilAlwaysPresentErrorRouter
               )
             end) =~ ~r/allow_nil\?: true.*can never be nil/s
    end
  end

  describe "path param allow_nil? integration — sometimes present error" do
    test "raises when :provider is a path param at some mounts but has allow_nil?: false" do
      assert route_error(fn ->
               CodegenTestHelper.generate_controller_content(
                 router: AshTypescript.Test.AllowNilSometimesPresentErrorRouter
               )
             end) =~ ~r/allow_nil\?: false.*will be nil at others/s
    end
  end

  describe "path param allow_nil? integration — asymmetric multi-mount happy path" do
    setup do
      typescript =
        CodegenTestHelper.generate_controller_content(
          router: AshTypescript.Test.ControllerResourceMultiMountRouter
        )

      %{typescript: typescript}
    end

    test "generates admin profile path with user_id as path param", %{typescript: typescript} do
      assert String.contains?(typescript, "export function adminProfilePath(")
      assert String.contains?(typescript, "path: { userId: string }")
    end

    test "admin profile path uses path param in URL template", %{typescript: typescript} do
      [_, after_admin_profile] =
        String.split(typescript, "export function adminProfilePath(", parts: 2)

      [admin_profile_body | _] = String.split(after_admin_profile, "\n}\n", parts: 2)
      assert String.contains?(admin_profile_body, "${pathSegment(\"userId\", path.userId)}")
    end

    test "generates app profile path with user_id as query param", %{typescript: typescript} do
      assert String.contains?(typescript, "export function appProfilePath(")

      [_, after_app_profile] =
        String.split(typescript, "export function appProfilePath(", parts: 2)

      [app_profile_body | _] = String.split(after_app_profile, "\n}\n", parts: 2)
      refute String.contains?(app_profile_body, "${path.userId}")
      assert String.contains?(app_profile_body, "query")
    end

    test "admin and app profile paths point to different URLs", %{typescript: typescript} do
      assert String.contains?(typescript, "Path helper for /admin/profile/:user_id")
      assert String.contains?(typescript, "Path helper for /app/profile")
    end
  end

  describe "PATCH route with path params and input" do
    test "generates typed input type for update_provider action excluding path params", %{
      typescript: typescript
    } do
      assert String.contains?(typescript, "export type UpdateProviderInput = {")
      assert String.contains?(typescript, "enabled: boolean;")
      assert String.contains?(typescript, "displayName?: string | null | undefined;")
      refute String.contains?(typescript, "UpdateProviderInput = {\n  provider")
    end

    test "generates async function with path and input params", %{typescript: typescript} do
      assert String.contains?(typescript, "export async function updateProvider(")
      assert String.contains?(typescript, "path: { provider: string }")
      assert String.contains?(typescript, "input: UpdateProviderInput")
      assert String.contains?(typescript, "Promise<Response>")
    end

    test "update_provider function sends PATCH with JSON body via helper", %{
      typescript: typescript
    } do
      assert String.contains?(typescript, "\"PATCH\", \"updateProvider\", JSON.stringify(input)")
    end

    test "update_provider function uses path object for URL template", %{typescript: typescript} do
      assert String.contains?(typescript, "${pathSegment(\"provider\", path.provider)}")
    end

    test "generates JSDoc for PATCH action", %{typescript: typescript} do
      assert String.contains?(typescript, "PATCH /auth/providers/:provider")
    end

    test "generates path helper alongside PATCH action function", %{typescript: typescript} do
      assert String.contains?(typescript, "export function updateProviderPath(")
      assert String.contains?(typescript, "path: { provider: string }")
      assert String.contains?(typescript, "Path helper for /auth/providers/:provider")
    end
  end

  defmodule ReservedParamSession do
    @moduledoc false
    use AshTypescript.TypedController

    typed_controller do
      module_name AshTypescript.Test.ReservedParamController

      get :show_item do
        run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "OK") end
        argument :new, :string, allow_nil?: false
        returns :map
        constraints fields: [id: [type: :string, allow_nil?: false]]
      end

      patch :update_item do
        run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "OK") end
        argument :new, :string, allow_nil?: false
        argument :title, :string
      end
    end
  end

  defmodule ReservedParamRouter do
    @moduledoc false
    use Phoenix.Router

    scope "/" do
      get("/items/:new", AshTypescript.Test.ReservedParamController, :show_item)
      patch("/items/:new", AshTypescript.Test.ReservedParamController, :update_item)
    end
  end

  defp reserved_param_content do
    manifest = AshTypescript.Test.InlineManifest.build!(typed_controllers: [ReservedParamSession])

    AshTypescript.with_manifest(manifest, fn ->
      CodegenTestHelper.generate_controller_content(router: ReservedParamRouter)
    end)
  end

  describe "typed_controller_path_params_style: :args" do
    setup do
      previous = Application.get_env(:ash_typescript, :typed_controller_path_params_style)
      Application.put_env(:ash_typescript, :typed_controller_path_params_style, :args)

      typescript =
        CodegenTestHelper.generate_controller_content(
          router: AshTypescript.Test.ControllerResourceTestRouter
        )

      on_exit(fn ->
        if previous do
          Application.put_env(:ash_typescript, :typed_controller_path_params_style, previous)
        else
          Application.delete_env(:ash_typescript, :typed_controller_path_params_style)
        end
      end)

      %{typescript: typescript}
    end

    test "GET fetch functions pass positional path params through to the path helper" do
      typescript =
        CodegenTestHelper.generate_controller_content(
          router: AshTypescript.Test.ControllerResourceMultiMountRouter
        )

      assert String.contains?(
               typescript,
               "export async function adminProfile(userId: string, " <>
                 "query?: { bio?: string | null | undefined }, config?: TypedControllerConfig): " <>
                 "Promise<TypedControllerResponse<AdminProfileResult>> {\n" <>
                 "  return executeTypedControllerRequest(adminProfilePath(userId, query), "
             )
    end

    test "GET path helper uses flat positional args for path params", %{typescript: typescript} do
      assert String.contains?(typescript, "export function providerPagePath(provider: string,")
      refute String.contains?(typescript, "providerPagePath(path:")
    end

    test "GET path helper URL template accesses params directly", %{typescript: typescript} do
      [_, after_provider_page] =
        String.split(typescript, "export function providerPagePath(", parts: 2)

      [provider_page_body | _] = String.split(after_provider_page, "\n}\n", parts: 2)
      assert String.contains?(provider_page_body, "${pathSegment(\"provider\", provider)}")
      refute String.contains?(provider_page_body, "${path.provider}")
    end

    test "mutation action function uses flat positional args for path params", %{
      typescript: typescript
    } do
      assert String.contains?(
               typescript,
               "export async function updateProvider(provider: string,"
             )

      refute String.contains?(typescript, "updateProvider(path:")
    end

    test "mutation action function URL template accesses params directly", %{
      typescript: typescript
    } do
      [_, after_update_provider] =
        String.split(typescript, "export async function updateProvider(", parts: 2)

      [update_provider_body | _] = String.split(after_update_provider, "\n}\n", parts: 2)
      assert String.contains?(update_provider_body, "${pathSegment(\"provider\", provider)}")
      refute String.contains?(update_provider_body, "${path.provider}")
    end

    test "a path param named like a reserved word binds a safe local name" do
      typescript = reserved_param_content()

      assert typescript =~
               "export function showItemPath(newParam: string): string {\n" <>
                 "  return `/items/${pathSegment(\"new\", newParam)}`;"

      assert typescript =~
               "export async function showItem(newParam: string, config?: TypedControllerConfig)"

      assert typescript =~ "executeTypedControllerRequest(showItemPath(newParam), "

      assert typescript =~
               "export async function updateItem(newParam: string, input: UpdateItemInput"

      assert typescript =~ "`/items/${pathSegment(\"new\", newParam)}`, \"PATCH\""
      refute typescript =~ "(new: string"
      refute typescript =~ "pathSegment(\"new\", new)"
    end

    test "mutation path helper uses flat positional args", %{typescript: typescript} do
      assert String.contains?(typescript, "export function updateProviderPath(provider: string)")
      refute String.contains?(typescript, "updateProviderPath(path:")
    end
  end

  describe "typed_controller_mode: :paths_only" do
    setup do
      previous = Application.get_env(:ash_typescript, :typed_controller_mode)
      Application.put_env(:ash_typescript, :typed_controller_mode, :paths_only)

      typescript =
        CodegenTestHelper.generate_controller_content(
          router: AshTypescript.Test.ControllerResourceTestRouter
        )

      on_exit(fn ->
        if previous do
          Application.put_env(:ash_typescript, :typed_controller_mode, previous)
        else
          Application.delete_env(:ash_typescript, :typed_controller_mode)
        end
      end)

      %{typescript: typescript}
    end

    test "generates path helpers for all routes", %{typescript: typescript} do
      assert String.contains?(typescript, "export function authPath(")
      assert String.contains?(typescript, "export function providerPagePath(")
      assert String.contains?(typescript, "export function searchPath(")
      assert String.contains?(typescript, "export function loginPath(")
      assert String.contains?(typescript, "export function logoutPath(")
      assert String.contains?(typescript, "export function updateProviderPath(")
      assert String.contains?(typescript, "export function echoParamsPath(")
    end

    test "does not generate async action functions", %{typescript: typescript} do
      refute String.contains?(typescript, "async function")
      refute String.contains?(typescript, "executeTypedControllerRequest(")
      refute String.contains?(typescript, "Promise<Response>")
    end

    test "does not generate input types", %{typescript: typescript} do
      refute String.contains?(typescript, "export type LoginInput")
      refute String.contains?(typescript, "export type UpdateProviderInput")
      refute String.contains?(typescript, "export type EchoParamsInput")
    end

    test "still generates query params for GET routes", %{typescript: typescript} do
      assert String.contains?(typescript, "query?: { tab?: string | null | undefined }")

      assert String.contains?(
               typescript,
               "query: { q: string; page?: number | null | undefined; tags?: Array<string> | null | undefined }"
             )
    end

    test "does not generate TypedControllerConfig or helper", %{typescript: typescript} do
      refute String.contains?(typescript, "TypedControllerConfig")
      refute String.contains?(typescript, "executeTypedControllerRequest")
      refute String.contains?(typescript, "TypedControllerResponse")
    end

    test "does not generate fetch functions for GET routes declaring returns", %{
      typescript: typescript
    } do
      refute String.contains?(typescript, "export async function search(")
    end

    test "still exports result types", %{typescript: typescript} do
      assert String.contains?(typescript, "export type LoginResult = {")
      assert String.contains?(typescript, "export type SearchResult = Array<")
    end
  end

  describe "TypedControllerConfig interface and helper" do
    test "generates TypedControllerConfig interface", %{typescript: typescript} do
      assert String.contains?(typescript, "export interface TypedControllerConfig {")
      assert String.contains?(typescript, "headers?: Record<string, string>")
      assert String.contains?(typescript, "fetchOptions?: RequestInit")
      assert String.contains?(typescript, "customFetch?: (")
    end

    test "generates executeTypedControllerRequest helper", %{typescript: typescript} do
      assert String.contains?(typescript, "export async function executeTypedControllerRequest(")
      assert String.contains?(typescript, "url: string")
      assert String.contains?(typescript, "method: string")
      assert String.contains?(typescript, "actionName: string")
      assert String.contains?(typescript, "body: string | undefined")
      assert String.contains?(typescript, "config?: TypedControllerConfig")
    end

    test "mutation functions call executeTypedControllerRequest", %{typescript: typescript} do
      assert String.contains?(typescript, "return executeTypedControllerRequest(")
    end

    test "no hookCtx field when hooks not configured" do
      prev_before = Application.get_env(:ash_typescript, :typed_controller_before_request_hook)
      prev_after = Application.get_env(:ash_typescript, :typed_controller_after_request_hook)
      prev_ctx = Application.get_env(:ash_typescript, :typed_controller_hook_context_type)

      Application.delete_env(:ash_typescript, :typed_controller_before_request_hook)
      Application.delete_env(:ash_typescript, :typed_controller_after_request_hook)
      Application.delete_env(:ash_typescript, :typed_controller_hook_context_type)

      typescript =
        CodegenTestHelper.generate_controller_content(
          router: AshTypescript.Test.ControllerResourceTestRouter
        )

      reset_env(:typed_controller_before_request_hook, prev_before)
      reset_env(:typed_controller_after_request_hook, prev_after)
      reset_env(:typed_controller_hook_context_type, prev_ctx)

      refute String.contains?(typescript, "hookCtx?:")
      refute String.contains?(typescript, "TypedControllerHookContext")
    end
  end

  describe "typed controller hooks" do
    setup do
      prev_before = Application.get_env(:ash_typescript, :typed_controller_before_request_hook)
      prev_after = Application.get_env(:ash_typescript, :typed_controller_after_request_hook)
      prev_ctx = Application.get_env(:ash_typescript, :typed_controller_hook_context_type)

      Application.put_env(
        :ash_typescript,
        :typed_controller_before_request_hook,
        "RouteHooks.beforeRequest"
      )

      Application.put_env(
        :ash_typescript,
        :typed_controller_after_request_hook,
        "RouteHooks.afterRequest"
      )

      Application.put_env(
        :ash_typescript,
        :typed_controller_hook_context_type,
        "MyRouteHookContext"
      )

      typescript =
        CodegenTestHelper.generate_controller_content(
          router: AshTypescript.Test.ControllerResourceTestRouter
        )

      on_exit(fn ->
        reset_env(:typed_controller_before_request_hook, prev_before)
        reset_env(:typed_controller_after_request_hook, prev_after)
        reset_env(:typed_controller_hook_context_type, prev_ctx)
      end)

      %{typescript: typescript}
    end

    test "generates hook context type", %{typescript: typescript} do
      assert String.contains?(
               typescript,
               "export type TypedControllerHookContext = MyRouteHookContext;"
             )
    end

    test "generates hookCtx field in config interface", %{typescript: typescript} do
      assert String.contains?(typescript, "hookCtx?: TypedControllerHookContext;")
    end

    test "before hook call appears in helper", %{typescript: typescript} do
      assert String.contains?(typescript, "RouteHooks.beforeRequest")
      assert String.contains?(typescript, "processedConfig = await RouteHooks.beforeRequest(")
    end

    test "after hook call appears in helper", %{typescript: typescript} do
      assert String.contains?(typescript, "RouteHooks.afterRequest")
      assert String.contains?(typescript, "await RouteHooks.afterRequest(")
    end
  end

  describe "typed controller custom imports" do
    setup do
      prev = Application.get_env(:ash_typescript, :typed_controller_import_into_generated)

      Application.put_env(
        :ash_typescript,
        :typed_controller_import_into_generated,
        [%{import_name: "RouteHooks", file: "./test/ts/routeHooks.ts"}]
      )

      typescript =
        CodegenTestHelper.generate_controller_content(
          router: AshTypescript.Test.ControllerResourceTestRouter
        )

      on_exit(fn ->
        reset_env(:typed_controller_import_into_generated, prev)
      end)

      %{typescript: typescript}
    end

    test "custom imports appear in generated output", %{typescript: typescript} do
      assert String.contains?(
               typescript,
               "import * as RouteHooks from \"./routeHooks\";"
             )
    end
  end

  describe "Zod schema generation" do
    setup %{files: files} do
      zod = CodegenTestHelper.zod_content(files)
      %{zod: zod}
    end

    test "generates Zod schemas for mutation routes with input args", %{zod: zod} do
      assert String.contains?(zod, "export const loginZodSchema = z.object({")
      # Implicit min(1) from the folded allow_empty?: false string default —
      # the request handler applies string constraints, so "" is rejected
      # server-side for this required argument and the schema mirrors that
      assert String.contains?(zod, "code: z.string().min(1),")
      assert String.contains?(zod, "rememberMe: z.boolean().nullable().optional(),")
    end

    test "generates Zod schema for update_provider excluding path params", %{zod: zod} do
      assert String.contains?(zod, "export const updateProviderZodSchema = z.object({")
      assert String.contains?(zod, "enabled: z.boolean(),")
      assert String.contains?(zod, "displayName: z.string().min(1).nullable().optional(),")

      [_, after_schema] =
        String.split(zod, "export const updateProviderZodSchema = z.object({", parts: 2)

      [schema_body | _] = String.split(after_schema, "});", parts: 2)
      refute String.contains?(schema_body, "provider")
    end

    test "generates Zod import in zod file", %{zod: zod} do
      assert String.contains?(zod, "import { z } from \"zod\";")
    end

    test "no Zod schema for mutation routes without input args", %{zod: zod} do
      refute String.contains?(zod, "logoutZodSchema")
    end

    test "maps types correctly - string, boolean, integer", %{zod: zod} do
      assert String.contains?(zod, "export const echoParamsZodSchema = z.object({")

      [_, after_schema] =
        String.split(zod, "export const echoParamsZodSchema = z.object({", parts: 2)

      [schema_body | _] = String.split(after_schema, "});", parts: 2)
      assert String.contains?(schema_body, "name: z.string().min(1),")
      assert String.contains?(schema_body, "count: z.number().int().nullable().optional(),")
      assert String.contains?(schema_body, "active: z.boolean().nullable().optional(),")
    end
  end

  describe "Zod schema generation with type constraints" do
    setup %{files: files} do
      zod = CodegenTestHelper.zod_content(files)
      %{zod: zod}
    end

    test "generates string constraints: min_length, max_length, regex", %{zod: zod} do
      assert String.contains?(zod, "export const registerZodSchema = z.object({")

      [_, after_schema] =
        String.split(zod, "export const registerZodSchema = z.object({", parts: 2)

      [schema_body | _] = String.split(after_schema, "});", parts: 2)

      assert String.contains?(
               schema_body,
               "username: z.string().min(3).max(20).regex(/^[a-zA-Z0-9_]+$/),"
             )

      assert String.contains?(
               schema_body,
               "email: z.string().min(1).regex(/^[^@]+@[^@]+\\.[^@]+$/),"
             )
    end

    test "generates integer constraints: min, max", %{zod: zod} do
      [_, after_schema] =
        String.split(zod, "export const registerZodSchema = z.object({", parts: 2)

      [schema_body | _] = String.split(after_schema, "});", parts: 2)

      assert String.contains?(schema_body, "age: z.number().int().min(13).max(120),")
    end

    test "generates float constraints: min, max", %{zod: zod} do
      [_, after_schema] =
        String.split(zod, "export const registerZodSchema = z.object({", parts: 2)

      [schema_body | _] = String.split(after_schema, "});", parts: 2)

      assert String.contains?(
               schema_body,
               "score: z.number().min(0.0).max(100.0).nullable().optional(),"
             )
    end

    test "generates string max_length-only constraint", %{zod: zod} do
      [_, after_schema] =
        String.split(zod, "export const registerZodSchema = z.object({", parts: 2)

      [schema_body | _] = String.split(after_schema, "});", parts: 2)

      assert String.contains?(
               schema_body,
               "bio: z.string().min(1).max(500).nullable().optional(),"
             )
    end

    test "generates fixed-length string via min_length + max_length", %{zod: zod} do
      [_, after_schema] =
        String.split(zod, "export const registerZodSchema = z.object({", parts: 2)

      [schema_body | _] = String.split(after_schema, "});", parts: 2)

      assert String.contains?(
               schema_body,
               "inviteCode: z.string().min(8).max(8).nullable().optional(),"
             )
    end

    test "generates corresponding TypeScript input type in routes file", %{typescript: typescript} do
      assert String.contains?(typescript, "export type RegisterInput = {")
      assert String.contains?(typescript, "username: string;")
      assert String.contains?(typescript, "email: string;")
      assert String.contains?(typescript, "age: number;")
      assert String.contains?(typescript, "score?: number | null | undefined;")
      assert String.contains?(typescript, "bio?: string | null | undefined;")
      assert String.contains?(typescript, "inviteCode?: string | null | undefined;")
    end
  end

  describe "typed map argument type" do
    setup %{files: files} do
      %{zod: CodegenTestHelper.zod_content(files)}
    end

    test "generates input type with the typed map inline in routes file", %{
      typescript: typescript
    } do
      assert String.contains?(typescript, "export type CreateTaskInput = {")
      assert String.contains?(typescript, "title: string;")

      assert String.contains?(
               typescript,
               "metadata: {notes?: string | null | undefined, priorityLevel?: number | null | undefined};"
             )

      assert String.contains?(typescript, "priority?: number | null | undefined;")
    end

    test "generates Zod schema with the typed map inline", %{zod: zod} do
      assert String.contains?(zod, "export const createTaskRouteZodSchema = z.object({")

      [_, after_schema] =
        String.split(zod, "export const createTaskRouteZodSchema = z.object({", parts: 2)

      [schema_body | _] = String.split(after_schema, "});", parts: 2)

      assert String.contains?(schema_body, "title: z.string().min(1).max(200),")

      assert String.contains?(
               schema_body,
               "metadata: z.object({ notes: z.string().min(1).nullable().optional(), " <>
                 "priorityLevel: z.number().int().nullable().optional() }),"
             )

      assert String.contains?(
               schema_body,
               "priority: z.number().int().min(1).max(5).nullable().optional(),"
             )
    end

    test "generates action function for create_task in routes file", %{typescript: typescript} do
      assert String.contains?(typescript, "export async function createTask(")
      assert String.contains?(typescript, "input: CreateTaskInput")
    end
  end

  describe "Zod schema generation disabled" do
    setup do
      prev = Application.get_env(:ash_typescript, :generate_zod_schemas)
      Application.put_env(:ash_typescript, :generate_zod_schemas, false)

      typescript =
        CodegenTestHelper.generate_controller_content(
          router: AshTypescript.Test.ControllerResourceTestRouter
        )

      on_exit(fn -> reset_env(:generate_zod_schemas, prev) end)
      %{typescript: typescript}
    end

    test "no Zod schemas in output", %{typescript: typescript} do
      refute String.contains?(typescript, "z.object")
      refute String.contains?(typescript, "ZodSchema")
    end

    test "no Zod import", %{typescript: typescript} do
      refute String.contains?(typescript, "import { z }")
    end
  end

  describe "Valibot schema generation" do
    setup %{files: files} do
      valibot = CodegenTestHelper.valibot_content(files)
      %{valibot: valibot}
    end

    test "generates Valibot schemas for mutation routes with input args", %{valibot: valibot} do
      assert String.contains?(valibot, "export const loginValibotSchema = v.object({")
      # Implicit minLength(1) from the folded allow_empty?: false string default —
      # the request handler applies string constraints, so "" is rejected
      # server-side for this required argument and the schema mirrors that
      assert String.contains?(valibot, "code: v.pipe(v.string(), v.minLength(1)),")
      assert String.contains?(valibot, "rememberMe: v.optional(v.nullable(v.boolean())),")
    end

    test "generates Valibot schema for update_provider excluding path params", %{
      valibot: valibot
    } do
      assert String.contains?(valibot, "export const updateProviderValibotSchema = v.object({")
      assert String.contains?(valibot, "enabled: v.boolean(),")

      assert String.contains?(
               valibot,
               "displayName: v.optional(v.nullable(v.pipe(v.string(), v.minLength(1)))),"
             )

      [_, after_schema] =
        String.split(valibot, "export const updateProviderValibotSchema = v.object({", parts: 2)

      [schema_body | _] = String.split(after_schema, "});", parts: 2)
      refute String.contains?(schema_body, "provider")
    end

    test "generates Valibot import in valibot file", %{valibot: valibot} do
      assert String.contains?(valibot, "import * as v from \"valibot\";")
    end

    test "no Valibot schema for mutation routes without input args", %{valibot: valibot} do
      refute String.contains?(valibot, "logoutValibotSchema")
    end

    test "maps types correctly - string, boolean, integer", %{valibot: valibot} do
      assert String.contains?(valibot, "export const echoParamsValibotSchema = v.object({")

      [_, after_schema] =
        String.split(valibot, "export const echoParamsValibotSchema = v.object({", parts: 2)

      [schema_body | _] = String.split(after_schema, "});", parts: 2)
      assert String.contains?(schema_body, "name: v.pipe(v.string(), v.minLength(1)),")

      assert String.contains?(
               schema_body,
               "count: v.optional(v.nullable(v.pipe(v.number(), v.integer()))),"
             )

      assert String.contains?(schema_body, "active: v.optional(v.nullable(v.boolean())),")
    end

    test "generates string, integer, and float constraints", %{valibot: valibot} do
      assert String.contains?(valibot, "export const registerValibotSchema = v.object({")

      [_, after_schema] =
        String.split(valibot, "export const registerValibotSchema = v.object({", parts: 2)

      [schema_body | _] = String.split(after_schema, "});", parts: 2)

      assert String.contains?(
               schema_body,
               "username: v.pipe(v.string(), v.minLength(3), v.maxLength(20), v.regex(/^[a-zA-Z0-9_]+$/)),"
             )

      assert String.contains?(
               schema_body,
               "email: v.pipe(v.string(), v.minLength(1), v.regex(/^[^@]+@[^@]+\\.[^@]+$/)),"
             )

      assert String.contains?(
               schema_body,
               "age: v.pipe(v.number(), v.integer(), v.minValue(13), v.maxValue(120)),"
             )

      assert String.contains?(
               schema_body,
               "score: v.optional(v.nullable(v.pipe(v.number(), v.minValue(0.0), v.maxValue(100.0)))),"
             )
    end

    test "generates Valibot schema with the typed map inline", %{
      valibot: valibot
    } do
      assert String.contains?(valibot, "export const createTaskRouteValibotSchema = v.object({")

      [_, after_schema] =
        String.split(valibot, "export const createTaskRouteValibotSchema = v.object({", parts: 2)

      [schema_body | _] = String.split(after_schema, "});", parts: 2)

      assert String.contains?(
               schema_body,
               "title: v.pipe(v.string(), v.minLength(1), v.maxLength(200)),"
             )

      assert String.contains?(
               schema_body,
               "metadata: v.object({ notes: v.optional(v.nullable(v.pipe(v.string(), " <>
                 "v.minLength(1)))), priorityLevel: v.optional(v.nullable(v.pipe(v.number(), " <>
                 "v.integer()))) }),"
             )
    end
  end

  describe "Valibot schema generation disabled" do
    setup do
      prev = Application.get_env(:ash_typescript, :generate_valibot_schemas)
      Application.put_env(:ash_typescript, :generate_valibot_schemas, false)

      on_exit(fn -> reset_env(:generate_valibot_schemas, prev) end)
      :ok
    end

    test "collects no route Valibot schemas" do
      assert AshTypescript.TypedController.Codegen.collect_route_valibot_schemas(
               router: AshTypescript.Test.ControllerResourceTestRouter
             ) == []
    end
  end

  describe "JSDoc @see tags" do
    # Each tag names the referenced route's generated function: its fetch
    # function, or its path helper when it has none.
    test "generates @see tags on login path helper", %{typescript: typescript} do
      [_, after_login_path] =
        String.split(typescript, "/**\n * Path helper for /auth/login", parts: 2)

      [login_jsdoc | _] = String.split(after_login_path, "export function loginPath", parts: 2)
      # :auth only has a path helper; :logout (a POST) has a fetch function.
      assert login_jsdoc =~ " * @see authPath\n * @see logout\n"
    end

    test "generates @see tags on login action function", %{typescript: typescript} do
      [_, after_login_action] =
        String.split(typescript, "/**\n * POST /auth/login", parts: 2)

      [login_action_jsdoc | _] =
        String.split(after_login_action, "export async function login", parts: 2)

      assert login_action_jsdoc =~ " * @see authPath\n * @see logout\n"
    end

    test "routes without see do not have @see tags", %{typescript: typescript} do
      [_, after_auth_jsdoc] =
        String.split(typescript, "/**\n * Path helper for /auth\n", parts: 2)

      [auth_jsdoc | _] = String.split(after_auth_jsdoc, "export function authPath", parts: 2)
      refute String.contains?(auth_jsdoc, "@see")
    end
  end

  describe "route set and names come from the manifest" do
    alias AshTypescript.TypedController.Codegen
    alias AshTypescript.TypedController.Codegen.RouteConfigCollector

    test "every non-path argument is emitted under its RouteArgument.client_name", %{
      typescript: ts
    } do
      for route <- AshTypescript.Manifest.Custom.routes(),
          route.source_module == AshTypescript.Test.Session,
          input <- route.inputs do
        assert ts =~ input.client_name
      end
    end

    test "manifest_routes_config/1 groups manifest routes with their DSL routes" do
      assert [{AshTypescript.Test.Session, controller, dsl_routes}] =
               RouteConfigCollector.manifest_routes_config()

      assert controller ==
               AshTypescript.TypedController.Info.typed_controller_module_name!(
                 AshTypescript.Test.Session
               )

      assert Enum.all?(dsl_routes, &match?(%AshTypescript.TypedController.Dsl.Route{}, &1))

      assert Enum.map(dsl_routes, & &1.name) |> Enum.sort() ==
               for(r <- AshTypescript.Manifest.Custom.routes(), do: r.name) |> Enum.sort()
    end

    test "route_infos carry the manifest route" do
      [info | _] =
        Codegen.resolve_route_infos(
          AshTypescript.router(),
          RouteConfigCollector.manifest_routes_config()
        )

      assert %AshTypescript.Manifest.Route{source_module: AshTypescript.Test.Session} =
               info.manifest_route
    end

    test "the route set follows with_manifest/2, not config" do
      empty = AshTypescript.Test.InlineManifest.build!(typed_controllers: [], typed_channels: [])

      AshTypescript.with_manifest(empty, fn ->
        assert RouteConfigCollector.manifest_routes_config() == []
        assert Codegen.generate_controller_content(router: AshTypescript.router()) == ""
      end)
    end
  end

  describe "PUT and DELETE routes" do
    test "put and delete verb shortcuts generate typed fetch functions", %{
      typescript: typescript
    } do
      assert typescript =~
               "export type ReplaceProviderInput = {\n  name: string;\n};"

      assert typescript =~
               "export async function replaceProvider(input: ReplaceProviderInput, " <>
                 "config?: TypedControllerConfig): Promise<Response> {\n" <>
                 ~s[  return executeTypedControllerRequest("/providers/current", "PUT", ] <>
                 ~s["replaceProvider", JSON.stringify(input), config);]

      assert typescript =~
               "export async function removeProvider(config?: TypedControllerConfig): " <>
                 "Promise<Response> {\n" <>
                 ~s[  return executeTypedControllerRequest("/providers/current", "DELETE", ] <>
                 ~s["removeProvider", undefined, config);]
    end
  end

  describe "argument defaults" do
    test "an argument with a default is optional in TS", %{typescript: typescript} do
      assert typescript =~
               "export type DefaultsInput = {\n  pageSize?: number | undefined;\n  label?: string | null | undefined;\n};"

      assert typescript =~
               "export type DefaultsResult = {pageSize: number, label: string | null};"
    end
  end

  describe "path param names" do
    test "path params are named by the route's client names" do
      pascal =
        AshTypescript.Manifest.redecorate(AshTypescript.manifest(),
          output_formatter: :pascal_case
        )

      typescript =
        AshTypescript.with_manifest(pascal, fn ->
          CodegenTestHelper.generate_controller_content(
            router: AshTypescript.Test.ControllerResourceTestRouter
          )
        end)

      assert typescript =~ "export function ProviderPagePath(Path: { Provider: string }"
      assert typescript =~ "${pathSegment(\"Provider\", Path.Provider)}"
      refute typescript =~ "Path.provider"
    end
  end

  defp reset_env(key, nil), do: Application.delete_env(:ash_typescript, key)
  defp reset_env(key, value), do: Application.put_env(:ash_typescript, key, value)
end
