# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.TypedController.RouterIntrospectionTest do
  use ExUnit.Case

  alias AshTypescript.TypedController.Codegen.{RouteConfigCollector, RouterIntrospector}

  @moduletag :ash_typescript

  defp routes_config do
    RouteConfigCollector.manifest_routes_config()
  end

  describe "single mount router introspection" do
    test "introspects test router and matches routes to DSL config" do
      route_infos =
        RouterIntrospector.introspect(
          AshTypescript.Test.ControllerResourceTestRouter,
          routes_config()
        )

      assert length(route_infos) == 16

      auth = Enum.find(route_infos, &(&1.route.name == :auth))
      assert auth.path == "/auth"
      assert auth.method == :get
      assert auth.path_params == []
      assert auth.scope_prefix == nil

      provider_page = Enum.find(route_infos, &(&1.route.name == :provider_page))
      assert provider_page.path == "/auth/providers/:provider"
      assert provider_page.method == :get
      assert provider_page.path_params == [:provider]
      assert provider_page.scope_prefix == nil

      search = Enum.find(route_infos, &(&1.route.name == :search))
      assert search.path == "/search"
      assert search.method == :get
      assert search.path_params == []
      assert search.scope_prefix == nil

      login = Enum.find(route_infos, &(&1.route.name == :login))
      assert login.path == "/auth/login"
      assert login.method == :post
      assert login.scope_prefix == nil

      update_provider = Enum.find(route_infos, &(&1.route.name == :update_provider))
      assert update_provider.path == "/auth/providers/:provider"
      assert update_provider.method == :patch
      assert update_provider.path_params == [:provider]
      assert update_provider.scope_prefix == nil
    end
  end

  describe "multi-mount router introspection" do
    test "returns multiple entries per route with scope prefixes" do
      route_infos =
        RouterIntrospector.introspect(
          AshTypescript.Test.ControllerResourceMultiMountRouter,
          routes_config()
        )

      assert length(route_infos) == 32

      auth_routes = Enum.filter(route_infos, &(&1.route.name == :auth))
      assert length(auth_routes) == 2

      auth_prefixes = Enum.map(auth_routes, & &1.scope_prefix) |> Enum.sort()
      assert auth_prefixes == ["admin", "app"]

      admin_auth = Enum.find(auth_routes, &(&1.scope_prefix == "admin"))
      assert admin_auth.path == "/admin/auth"

      app_auth = Enum.find(auth_routes, &(&1.scope_prefix == "app"))
      assert app_auth.path == "/app/auth"

      provider_routes = Enum.filter(route_infos, &(&1.route.name == :provider_page))
      assert length(provider_routes) == 2

      admin_provider = Enum.find(provider_routes, &(&1.scope_prefix == "admin"))
      assert admin_provider.path == "/admin/auth/providers/:provider"
      assert admin_provider.path_params == [:provider]
    end
  end

  describe "nested scope router introspection" do
    test "resolves scope prefixes and path params through nested scopes" do
      route_infos =
        RouterIntrospector.introspect(
          AshTypescript.Test.ControllerResourceNestedScopeRouter,
          routes_config()
        )

      auth_routes = Enum.filter(route_infos, &(&1.route.name == :auth))
      assert length(auth_routes) == 3

      prefixes = auth_routes |> Enum.map(& &1.scope_prefix) |> Enum.sort()
      assert prefixes == ["api_v1", "api_v2", "legacy"]

      v1_auth = Enum.find(auth_routes, &(&1.scope_prefix == "api_v1"))
      assert v1_auth.path == "/api/v1/auth"

      provider_routes = Enum.filter(route_infos, &(&1.route.name == :provider_page))
      assert length(provider_routes) == 3

      v2_provider = Enum.find(provider_routes, &(&1.scope_prefix == "api_v2"))
      assert v2_provider.path == "/api/v2/auth/providers/:provider"
      assert v2_provider.path_params == [:provider]
    end
  end

  describe "multi-mount with as: on one mount" do
    test "the mount without as: has no scope prefix" do
      prefixes =
        AshTypescript.Test.ControllerResourceSingleAsRouter
        |> RouterIntrospector.introspect(routes_config())
        |> Enum.filter(&(&1.route.name == :login))
        |> Enum.map(&{&1.path, &1.scope_prefix})
        |> Enum.sort()

      assert prefixes == [{"/admin/auth/login", "admin"}, {"/auth/login", nil}]
    end
  end

  describe "multi-mount with as: names that end alike" do
    test "each mount keeps its whole scope prefix" do
      prefixes =
        AshTypescript.Test.ControllerResourceSuffixScopeRouter
        |> RouterIntrospector.introspect(routes_config())
        |> Enum.filter(&(&1.route.name == :login))
        |> Enum.map(&{&1.path, &1.scope_prefix})
        |> Enum.sort()

      assert prefixes == [
               {"/admin/auth/login", "admin"},
               {"/superadmin/auth/login", "superadmin"}
             ]
    end
  end

  describe "ambiguous mount detection" do
    defp ambiguous_mount_error do
      assert {:error, message} =
               catch_throw(
                 RouterIntrospector.introspect(
                   AshTypescript.Test.ControllerResourceAmbiguousRouter,
                   routes_config()
                 )
               )

      message
    end

    test "throws when controller is mounted at multiple paths without as: options" do
      assert ambiguous_mount_error() =~
               ~r/is mounted at several paths with the same Phoenix helper name/
    end

    test "error message includes the conflicting paths" do
      message = ambiguous_mount_error()

      assert message =~ "/admin"
      assert message =~ "/app"
      assert message =~ ":auth"
    end

    test "error message contains the unmangled controller module name" do
      assert ambiguous_mount_error() =~ "AshTypescript.Test.SessionController"
    end
  end
end
