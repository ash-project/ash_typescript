# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule Mix.Tasks.AshTypescript.InstallTest do
  use ExUnit.Case, async: false

  import Igniter.Test

  @moduletag :ash_typescript

  defp scaffolded_config do
    test_project()
    |> Igniter.compose_task("ash_typescript.install", ["--yes"])
    |> then(fn igniter ->
      igniter.rewrite
      |> Rewrite.source!("config/config.exs")
      |> Rewrite.Source.get(:content)
    end)
  end

  @router """
  defmodule TestWeb.Router do
    use TestWeb, :router

    pipeline :browser do
      plug :accepts, ["html"]
    end

    scope "/", TestWeb do
      pipe_through :browser
      get "/", PageController, :home
    end
  end
  """

  @router_with_rpc_routes """
  defmodule TestWeb.Router do
    use TestWeb, :router

    pipeline :browser do
      plug :accepts, ["html"]
    end

    scope "/", TestWeb do
      pipe_through :browser
      get "/", PageController, :home
      post "/rpc/run", AshTypescriptRpcController, :run
      post "/rpc/validate", AshTypescriptRpcController, :validate
    end
  end
  """

  defp installed_router(router \\ @router) do
    test_project(files: %{"lib/test_web/router.ex" => router})
    |> Igniter.compose_task("ash_typescript.install", ["--yes"])
    |> then(fn igniter ->
      igniter.rewrite
      |> Rewrite.source!("lib/test_web/router.ex")
      |> Rewrite.Source.get(:content)
    end)
  end

  defp put_endpoints(run_endpoint, validate_endpoint) do
    original_run = Application.get_env(:ash_typescript, :run_endpoint)
    original_validate = Application.get_env(:ash_typescript, :validate_endpoint)

    set_env(:run_endpoint, run_endpoint)
    set_env(:validate_endpoint, validate_endpoint)

    on_exit(fn ->
      set_env(:run_endpoint, original_run)
      set_env(:validate_endpoint, original_validate)
    end)
  end

  defp set_env(key, nil), do: Application.delete_env(:ash_typescript, key)
  defp set_env(key, value), do: Application.put_env(:ash_typescript, key, value)
  defp count(string, pattern), do: length(String.split(string, pattern)) - 1

  test "scaffolds zod and valibot config symmetrically" do
    config = scaffolded_config()

    assert config =~ "generate_zod_schemas: false"
    assert config =~ ~s(zod_import_path: "zod")
    assert config =~ ~s(zod_schema_suffix: "ZodSchema")

    assert config =~ "generate_valibot_schemas: false"
    assert config =~ ~s(valibot_import_path: "valibot")
    assert config =~ ~s(valibot_schema_suffix: "ValibotSchema")
  end

  test "scaffolds the required manifest module and core options" do
    config = scaffolded_config()

    assert config =~ "manifest: Test.AshTypescriptManifest"
    assert config =~ ~s(output_file: "assets/js/ash_rpc.ts")
    assert config =~ ~s(run_endpoint: "/rpc/run")
    assert config =~ ~s(validate_endpoint: "/rpc/validate")
  end

  test "adds RPC routes with real paths to the router" do
    put_endpoints(nil, nil)

    router = installed_router()

    assert router =~ ~s("/rpc/run", AshTypescriptRpcController, :run)
    assert router =~ ~s("/rpc/validate", AshTypescriptRpcController, :validate)
    refute router =~ ~s("", AshTypescriptRpcController)
  end

  test "falls back to the default for whichever endpoint is not configured" do
    put_endpoints("/api/rpc/run", nil)

    router = installed_router()

    assert router =~ ~s("/api/rpc/run", AshTypescriptRpcController, :run)
    assert router =~ ~s("/rpc/validate", AshTypescriptRpcController, :validate)
    refute router =~ ~s("", AshTypescriptRpcController)
  end

  test "uses configured endpoint paths when adding RPC routes" do
    put_endpoints("/api/rpc/run", "/api/rpc/validate")

    router = installed_router()

    assert router =~ ~s("/api/rpc/run", AshTypescriptRpcController, :run)
    assert router =~ ~s("/api/rpc/validate", AshTypescriptRpcController, :validate)
    refute router =~ ~s("/rpc/run")
    refute router =~ ~s("/rpc/validate")
  end

  test "does not add RPC routes that are already in the router" do
    router = installed_router(@router_with_rpc_routes)

    assert count(router, "AshTypescriptRpcController, :run") == 1
    assert count(router, "AshTypescriptRpcController, :validate") == 1
  end

  test "the installer writes no input_field_formatter" do
    config = scaffolded_config()

    assert config =~ "output_field_formatter: :camel_case"
    refute config =~ "input_field_formatter"
  end

  test "the generated RPC controller uses AshRpc.Plug with AshTypescript.RpcProfile" do
    igniter =
      test_project()
      |> Igniter.compose_task("ash_typescript.install", ["--yes"])

    path = "lib/test_web/controllers/ash_typescript_rpc_controller.ex"
    source = igniter.rewrite |> Rewrite.source!(path) |> Rewrite.Source.get(:content)

    assert source =~ "AshRpc.Plug.run(conn, AshTypescript.RpcProfile)"
    assert source =~ "AshRpc.Plug.validate(conn, AshTypescript.RpcProfile)"
    refute source =~ "AshTypescript.Rpc.run_action"
  end

  test "the generated RPC controller lets AshRpc.Plug send the response" do
    source = generated_controller()

    assert {:ok, ast} = Code.string_to_quoted(source)
    assert defined_functions(ast) == [run: 2, validate: 2]

    assert remote_calls(ast) == [
             {AshRpc.Plug, :run, 2},
             {AshRpc.Plug, :validate, 2}
           ]

    for {module, function, arity} <- remote_calls(ast) do
      assert Code.ensure_loaded?(module) and function_exported?(module, function, arity),
             "#{inspect(module)}.#{function}/#{arity} does not exist"
    end

    assert Code.ensure_loaded?(AshTypescript.RpcProfile)
    refute source =~ "json("
  end

  # What phoenix_vite's installer creates; `compose_task` doesn't run the
  # `installs` of `info/2`, so a Vite install in a test brings its own.
  @vite_config """
  import { defineConfig } from 'vite'

  export default defineConfig({
    plugins: [
    ],
  })
  """

  defp install(argv, files \\ %{}),
    do: Igniter.compose_task(phx_test_project(files: files), "ash_typescript.install", argv)

  describe "--bundler vite" do
    test "without phoenix_vite's config tells the user to rerun with the flag" do
      igniter = install(["--yes", "--framework", "react", "--bundler", "vite"])

      assert igniter.issues == [
               "Vite needs phoenix_vite, which the installer only adds when the bundler is " <>
                 "given on the command line. Rerun with " <>
                 "`mix igniter.install ash_typescript --framework react --bundler vite`."
             ]

      refute_creates(igniter, "lib/test_web/controllers/ash_typescript_rpc_controller.ex")
    end

    test "with phoenix_vite's config adds the framework's plugin" do
      igniter =
        install(["--yes", "--framework", "react", "--bundler", "vite"], %{
          "assets/vite.config.mjs" => @vite_config
        })

      assert igniter.issues == []

      assert igniter.rewrite
             |> Rewrite.source!("assets/vite.config.mjs")
             |> Rewrite.Source.get(:content) =~ "react()"
    end
  end

  describe "--inertia" do
    test "without a framework reports that Inertia needs one and sets nothing up" do
      igniter = install(["--yes", "--inertia"])

      assert igniter.issues == ["Inertia requires a framework to be specified."]
      refute_creates(igniter, "lib/test_web/controllers/ash_typescript_rpc_controller.ex")
    end

    test "with solid reports that Solid is not supported" do
      igniter = install(["--yes", "--framework", "solid", "--inertia"])

      assert igniter.issues == ["Solid is not currently supported with Inertia."]
    end

    test "with vite reports that Inertia needs esbuild" do
      igniter =
        install(["--yes", "--framework", "react", "--bundler", "vite", "--inertia"], %{
          "assets/vite.config.mjs" => @vite_config
        })

      assert igniter.issues == ["Inertia currently only supports esbuild."]
    end

    test "with a supported framework and esbuild sets up Inertia" do
      igniter = install(["--yes", "--framework", "react", "--inertia"])

      assert igniter.issues == []
      assert_creates(igniter, "assets/js/ssr.tsx")
    end

    test "is not asked for without the flag where it can't apply" do
      for argv <- [
            ["--yes"],
            ["--yes", "--framework", "solid"],
            ["--yes", "--framework", "react", "--bundler", "vite"]
          ] do
        igniter = install(argv, %{"assets/vite.config.mjs" => @vite_config})
        assert igniter.issues == [], inspect(argv)
      end
    end
  end

  describe "prompts" do
    setup do
      shell = Mix.shell()
      Mix.shell(Mix.Shell.Process)
      on_exit(fn -> Mix.shell(shell) end)
    end

    test "without --bun and --inertia asks for both" do
      send(self(), {:mix_shell_input, :prompt, "n"})
      send(self(), {:mix_shell_input, :prompt, "y"})

      igniter = install(["--framework", "react", "--bundler", "esbuild"])

      assert_received {:mix_shell, :prompt, ["Use Bun instead of npm? [Y/n]"]}
      assert_received {:mix_shell, :prompt, ["Use Inertia.js for server-side rendering? [Y/n]"]}
      assert igniter.issues == []
      assert_creates(igniter, "assets/js/ssr.tsx")
    end

    test "with solid asks for Bun but not for Inertia" do
      send(self(), {:mix_shell_input, :prompt, "n"})

      igniter = install(["--framework", "solid", "--bundler", "esbuild"])

      assert igniter.issues == []
      assert_received {:mix_shell, :prompt, ["Use Bun instead of npm? [Y/n]"]}
      refute_received {:mix_shell, :prompt, _}
    end

    test "with vite asks for neither Bun nor Inertia" do
      igniter =
        install(["--framework", "react", "--bundler", "vite"], %{
          "assets/vite.config.mjs" => @vite_config
        })

      assert igniter.issues == []
      refute_received {:mix_shell, :prompt, _}
    end

    test "without a framework asks for neither Bun nor Inertia" do
      # Enter picks the framework prompt's default, "None".
      send(self(), {:mix_shell_input, :prompt, ""})

      igniter = install([])

      assert igniter.issues == []
      assert_received {:mix_shell, :prompt, [framework_prompt]}
      assert framework_prompt =~ "framework"
      refute_received {:mix_shell, :prompt, _}
    end
  end

  defp generated_controller do
    test_project()
    |> Igniter.compose_task("ash_typescript.install", ["--yes"])
    |> Map.fetch!(:rewrite)
    |> Rewrite.source!("lib/test_web/controllers/ash_typescript_rpc_controller.ex")
    |> Rewrite.Source.get(:content)
  end

  defp defined_functions(ast) do
    ast
    |> Macro.prewalk([], fn
      {:def, _, [{name, _, args} | _]} = node, acc -> {node, [{name, length(args)} | acc]}
      node, acc -> {node, acc}
    end)
    |> elem(1)
    |> Enum.reverse()
  end

  defp remote_calls(ast) do
    ast
    |> Macro.prewalk([], fn
      {{:., _, [{:__aliases__, _, parts}, function]}, _, args} = node, acc ->
        {node, [{Module.concat(parts), function, length(args)} | acc]}

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
    |> Enum.reverse()
  end
end
