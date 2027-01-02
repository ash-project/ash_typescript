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

  test "mounts the RPC routes at /rpc/run and /rpc/validate whatever the endpoint config says" do
    put_endpoints("/api/rpc/run", "/api/rpc/validate")

    router = installed_router()

    assert router =~ ~s("/rpc/run", AshTypescriptRpcController, :run)
    assert router =~ ~s("/rpc/validate", AshTypescriptRpcController, :validate)
    refute router =~ "/api/rpc/"
  end

  test "a {:runtime_expr, ...} endpoint in config doesn't break the install" do
    put_endpoints({:runtime_expr, "x"}, {:runtime_expr, "y"})

    router = installed_router()

    assert router =~ ~s("/rpc/run", AshTypescriptRpcController, :run)
    assert router =~ ~s("/rpc/validate", AshTypescriptRpcController, :validate)
  end

  test "a full URL endpoint in config still mounts the fixed paths" do
    put_endpoints("https://api.example.com/rpc/run", nil)

    router = installed_router()

    assert router =~ ~s("/rpc/run", AshTypescriptRpcController, :run)
    assert router =~ ~s("/rpc/validate", AshTypescriptRpcController, :validate)
    refute router =~ "https://api.example.com"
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

  test "the generated RPC controller uses AshRpc.Plug with the generated profile" do
    source = generated_controller()

    assert source =~ "AshRpc.Plug.run(conn, Test.RpcProfile)"
    assert source =~ "AshRpc.Plug.validate(conn, Test.RpcProfile)"
  end

  describe "the generated RPC profile" do
    @profile_path "lib/test/rpc_profile.ex"
    @manifest_path "lib/test/ash_typescript_manifest.ex"

    defp install_core(files \\ %{}),
      do: Igniter.compose_task(test_project(files: files), "ash_typescript.install", ["--yes"])

    defp content(igniter, path),
      do: igniter.rewrite |> Rewrite.source!(path) |> Rewrite.Source.get(:content)

    test "shows internals only under the dev switch" do
      igniter = install_core()

      assert content(igniter, @profile_path) == """
             defmodule Test.RpcProfile do
               @moduledoc \"\"\"
               The settings of the RPC endpoints, for the RPC controller and typed queries.
               See `AshRpc.Profile` for every callback.
               \"\"\"

               use AshTypescript.RpcProfile

               # Sends clients what an error otherwise leaves out: hints for developers, policy
               # breakdowns and the messages of exceptions. Only on in config/dev.exs.
               @debug_errors? Application.compile_env(:test, :rpc_debug_errors?, false)

               @impl AshRpc.Profile
               def show_error_details?, do: @debug_errors?

               @impl AshRpc.Profile
               def show_policy_breakdowns?, do: @debug_errors?

               @impl AshRpc.Profile
               def show_raised_errors?, do: @debug_errors?
             end
             """

      assert content(igniter, "config/dev.exs") =~ "config :test, rpc_debug_errors?: true"

      for file <- ["config/config.exs", "config/test.exs", "config/prod.exs"] do
        refute content(igniter, file) =~ "rpc_debug_errors?"
      end
    end

    test "compiles, with every setting following the switch" do
      source = content(install_core(), @profile_path)
      on_exit(fn -> Application.delete_env(:test, :rpc_debug_errors?) end)

      for {env, expected} <- [{nil, false}, {true, true}] do
        if env, do: Application.put_env(:test, :rpc_debug_errors?, env)
        [{profile, _}] = Code.compile_string(source)

        assert profile.show_error_details?() == expected
        assert profile.show_policy_breakdowns?() == expected
        assert profile.show_raised_errors?() == expected
        assert profile.stale_client_hint() == AshTypescript.RpcProfile.stale_client_hint()

        :code.purge(profile)
        :code.delete(profile)
      end
    end

    test "is the manifest module's rpc_profile" do
      igniter = install_core()

      assert content(igniter, @manifest_path) =~
               "use AshTypescript.Manifest, otp_app: :test, rpc_profile: Test.RpcProfile"

      refute Enum.any?(igniter.notices, &(&1 =~ "rpc_profile:"))
    end

    test "an existing manifest module is left alone, and a notice says how to use the profile" do
      manifest = """
      defmodule Test.AshTypescriptManifest do
        use AshTypescript.Manifest, otp_app: :test
      end
      """

      igniter = install_core(%{@manifest_path => manifest})

      assert content(igniter, @manifest_path) == manifest

      assert Enum.any?(igniter.notices, fn notice ->
               notice =~
                 "Test.AshTypescriptManifest already exists. Add `rpc_profile: Test.RpcProfile` to it"
             end)
    end

    test "an existing Test.RpcProfile is kept, and used, without the dev switch" do
      profile = """
      defmodule Test.RpcProfile do
        use AshTypescript.RpcProfile
      end
      """

      igniter = install_core(%{@profile_path => profile})

      assert content(igniter, @profile_path) == profile
      refute content(igniter, "config/config.exs") =~ "rpc_debug_errors?"
      refute Igniter.exists?(igniter, "config/dev.exs")
      assert content(igniter, @manifest_path) =~ "rpc_profile: Test.RpcProfile"

      assert content(igniter, "lib/test_web/controllers/ash_typescript_rpc_controller.ex") =~
               "AshRpc.Plug.run(conn, Test.RpcProfile)"
    end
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

  describe "info/2" do
    alias Mix.Tasks.AshTypescript.Install

    test "adds phoenix_vite for --bundler vite with a framework" do
      assert Install.info(["--framework", "react", "--bundler", "vite"], nil).installs ==
               [{:phoenix_vite, "~> 0.4.2"}]
    end

    test "adds phoenix_vite for --bundler=vite" do
      assert Install.info(["--framework=react", "--bundler=vite"], nil).installs ==
               [{:phoenix_vite, "~> 0.4.2"}]
    end

    test "adds nothing for --bundler vite without --framework" do
      assert Install.info(["--bundler", "vite"], nil).installs == []
    end

    test "adds nothing for an unsupported framework" do
      assert Install.info(["--framework", "angular", "--bundler", "vite"], nil).installs == []
    end

    # Inertia only supports esbuild, so the install stops; Igniter would have
    # applied the installs first.
    test "adds nothing for --bundler vite with --inertia" do
      assert Install.info(["--framework", "react", "--bundler", "vite", "--inertia"], nil).installs ==
               []
    end

    test "adds phoenix_vite for --bundler vite with --no-inertia" do
      assert Install.info(["--framework", "react", "--bundler", "vite", "--no-inertia"], nil).installs ==
               [{:phoenix_vite, "~> 0.4.2"}]
    end
  end

  @bundler_needs_framework "--bundler needs a framework: pass --framework too, or leave --bundler out."

  describe "--bundler without a framework" do
    test "reports that it needs one and sets nothing up" do
      igniter = install(["--yes", "--bundler", "vite"])

      assert igniter.issues == [@bundler_needs_framework]
      refute_creates(igniter, "lib/test_web/controllers/ash_typescript_rpc_controller.ex")
    end

    test "--bundler esbuild reports the same issue" do
      igniter = install(["--yes", "--bundler", "esbuild"])

      assert igniter.issues == [@bundler_needs_framework]
    end
  end

  describe "an invalid framework" do
    test "with --bundler vite reports only the framework issue" do
      igniter = install(["--yes", "--framework", "angular", "--bundler", "vite"])

      assert igniter.issues == [
               "Invalid framework 'angular'. Supported: react, vue, svelte, solid"
             ]
    end
  end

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

    test "typing 0 at the framework prompt picks None" do
      send(self(), {:mix_shell_input, :prompt, "0"})

      igniter = install([])

      assert igniter.issues == []
      assert_received {:mix_shell, :prompt, [framework_prompt]}
      assert framework_prompt =~ "framework"
      refute_received {:mix_shell, :prompt, _}
      refute_creates(igniter, "assets/js/index.tsx")
    end

    test "an invalid --framework is reported before any prompt" do
      igniter = install(["--framework", "angular"], %{"assets/vite.config.mjs" => @vite_config})

      assert igniter.issues == [
               "Invalid framework 'angular'. Supported: react, vue, svelte, solid"
             ]

      refute_received {:mix_shell, :prompt, _}
    end

    test "an invalid --bundler is reported before any prompt" do
      igniter = install(["--framework", "react", "--bundler", "webpack"])

      assert igniter.issues == ["Invalid bundler 'webpack'. Supported: esbuild, vite"]
      refute_received {:mix_shell, :prompt, _}
    end

    test "--bundler with None picked at the prompt reports that it needs a framework" do
      send(self(), {:mix_shell_input, :prompt, "0"})

      igniter = install(["--bundler", "vite"])

      assert igniter.issues == [@bundler_needs_framework]
    end

    test "without phoenix_vite's config the bundler isn't asked and esbuild is used" do
      send(self(), {:mix_shell_input, :prompt, "n"})
      send(self(), {:mix_shell_input, :prompt, "n"})

      igniter = install(["--framework", "react"])

      assert igniter.issues == []
      assert_received {:mix_shell, :prompt, ["Use Bun instead of npm? [Y/n]"]}
      assert_received {:mix_shell, :prompt, ["Use Inertia.js for server-side rendering? [Y/n]"]}
      refute_received {:mix_shell, :prompt, _}
      assert_creates(igniter, "assets/js/index.tsx")
      refute_creates(igniter, "assets/vite.config.mjs")

      assert Enum.any?(
               igniter.notices,
               &(&1 =~
                   "To use Vite, rerun with " <>
                     "`mix igniter.install ash_typescript --framework react --bundler vite`.")
             )
    end

    test "with Inertia chosen there is no Vite hint, since Inertia needs esbuild" do
      send(self(), {:mix_shell_input, :prompt, "n"})
      send(self(), {:mix_shell_input, :prompt, "y"})

      igniter = install(["--framework", "react"])

      assert igniter.issues == []
      assert_received {:mix_shell, :prompt, ["Use Bun instead of npm? [Y/n]"]}
      assert_received {:mix_shell, :prompt, ["Use Inertia.js for server-side rendering? [Y/n]"]}
      assert_creates(igniter, "assets/js/ssr.tsx")
      refute Enum.any?(igniter.notices, &(&1 =~ "--bundler vite"))
    end

    test "with phoenix_vite's config the bundler is asked" do
      send(self(), {:mix_shell_input, :prompt, "1"})

      igniter = install(["--framework", "react"], %{"assets/vite.config.mjs" => @vite_config})

      assert igniter.issues == []
      assert_received {:mix_shell, :prompt, [bundler_prompt]}
      assert bundler_prompt =~ "Which bundler"
      refute_received {:mix_shell, :prompt, _}

      assert igniter.rewrite
             |> Rewrite.source!("assets/vite.config.mjs")
             |> Rewrite.Source.get(:content) =~ "react()"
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
