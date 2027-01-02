# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

if Code.ensure_loaded?(Igniter) do
  defmodule Mix.Tasks.AshTypescript.Install do
    @shortdoc "Installs AshTypescript into a project. Should be called with `mix igniter.install ash_typescript`"

    @moduledoc """
    #{@shortdoc}

    ## Options

    Each option left out is asked for interactively where it applies; with
    `--yes`, the defaults are used instead (no framework, esbuild, npm, no
    Inertia).

    * `--framework` - The frontend framework to use (react, vue, svelte, solid).
      If omitted, you'll be prompted to choose one, or none (TypeScript RPC only).

    * `--bundler` - The bundler to use (esbuild, vite). Default: esbuild. Needs
      a framework; without one the install stops with an error.
      Vite is set up by `phoenix_vite`, which the installer only adds when
      `--framework` and `--bundler vite` are given here, without `--inertia`. The bundler is only
      asked for when `phoenix_vite` is already set up (`assets/vite.config.mjs`);
      otherwise esbuild is used and the closing notice says how to get Vite.

    * `--bun` - Use Bun instead of npm for package management. If omitted,
      you'll be asked when a framework is set up with esbuild (the only setup
      that runs package installs).

    * `--inertia` - Install with Inertia.js support for SSR.
      Requires a framework other than solid and `--bundler esbuild`; any other
      combination stops the install with an error. If omitted, you'll be asked
      when the framework and bundler support it.

    The installer also creates an RPC profile, `MyApp.RpcProfile`. It sends
    clients the details of errors only under
    `config :my_app, rpc_debug_errors?: true`, set in `config/dev.exs`.

    The RPC routes are always mounted at `/rpc/run` and `/rpc/validate`.
    `run_endpoint` and `validate_endpoint` only set the URL the generated
    client calls; to serve RPC elsewhere, move the routes in the router too.

    ## Examples

        mix igniter.install ash_typescript
        mix igniter.install ash_typescript --framework react --bundler vite
        mix igniter.install ash_typescript --framework svelte --inertia
    """

    use Igniter.Mix.Task

    alias AshTypescript.Installer.{Esbuild, Framework, Inertia, Layout, PackageJson, Vite}
    @default_run_endpoint "/rpc/run"
    @default_validate_endpoint "/rpc/validate"

    @impl Igniter.Mix.Task
    def info(argv, _source) do
      {opts, _, _} =
        OptionParser.parse(argv,
          switches: [framework: :string, bundler: :string, inertia: :boolean]
        )

      # Inertia with Vite stops the install (Inertia only supports esbuild), and
      # Igniter applies `installs` before the task runs: add nothing then.
      installs =
        if opts[:bundler] == "vite" and opts[:framework] in Framework.valid_frameworks() and
             opts[:inertia] != true,
           do: [{:phoenix_vite, "~> 0.4.2"}],
           else: []

      %Igniter.Mix.Task.Info{
        group: :ash,
        installs: installs,
        schema: [framework: :string, bundler: :string, bun: :boolean, inertia: :boolean],
        # No defaults for `bun` and `inertia`: Igniter merges defaults into the
        # options, and an unset flag is what makes the installer ask.
        defaults: [framework: nil, bundler: nil],
        composes: [],
        extra_args?: true
      }
    end

    @impl Igniter.Mix.Task
    def igniter(igniter) do
      app_name = Igniter.Project.Application.app_name(igniter)
      web_module = Igniter.Libs.Phoenix.web_module(igniter)
      yes? = igniter.args.options[:yes] || false

      # Resolve options: CLI flags take precedence, otherwise prompt interactively.
      # Each flag is checked as soon as it is resolved, so an unsupported one stops
      # the install before any later prompt.
      framework = resolve_framework(igniter, yes?)

      with :ok <- check(igniter, Framework.validate_framework(igniter, framework)),
           {bundler, vite_hint?} = resolve_bundler(igniter, framework, yes?),
           :ok <-
             check(
               igniter,
               igniter
               |> Framework.validate_bundler(bundler)
               |> validate_bundler_needs_framework(framework)
             ),
           use_bun = resolve_package_manager(igniter, framework, bundler, yes?),
           use_inertia = resolve_inertia(igniter, framework, bundler, yes?),
           :ok <-
             check(
               igniter,
               validate_inertia_constraints(igniter, framework, bundler, use_inertia)
             ),
           # The Vite check's rerun hint only makes sense for otherwise valid options.
           :ok <- check(igniter, validate_vite_setup(igniter, framework, bundler)) do
        igniter
        |> install(app_name, web_module, framework, bundler, use_bun, use_inertia)
        |> add_next_steps_notice(framework, bundler, use_inertia, vite_hint?)
      else
        # An unsupported option stops the install before anything is set up.
        {:issues, validated} -> validated
      end
    end

    defp check(igniter, validated) do
      if length(validated.issues) > length(igniter.issues),
        do: {:issues, validated},
        else: :ok
    end

    defp install(igniter, app_name, web_module, framework, bundler, use_bun, use_inertia) do
      # Core setup (always runs)
      # Note: phoenix_vite is installed via `installs` in info/2 (--framework + --bundler vite)
      igniter =
        igniter
        |> Igniter.Project.IgniterConfig.add_extension(Igniter.Extensions.Phoenix)
        |> Igniter.Project.Formatter.import_dep(:ash_typescript)
        |> add_ash_typescript_config()
        |> create_rpc_profile(app_name)
        |> create_manifest_module(app_name)
        |> create_rpc_controller(web_module)
        |> add_rpc_routes(web_module)
        |> Vite.maybe_fix_runtime_manifest_cache(bundler, app_name)

      # Framework-specific setup
      igniter =
        setup_framework(igniter, app_name, web_module, framework, bundler, use_bun, use_inertia)

      # Finalize
      if framework do
        Igniter.add_task(igniter, "assets.setup")
      else
        igniter
      end
    end

    # -- Interactive prompt resolution --

    defp resolve_framework(igniter, yes?) do
      case Keyword.get(igniter.args.options, :framework) do
        nil ->
          if yes? do
            nil
          else
            # `select/3` treats a `nil` item as an invalid choice, so "None" is
            # a sentinel mapped back to `nil`.
            "Which frontend framework would you like to use?"
            |> Igniter.Util.IO.select(
              ["none", "react", "vue", "svelte", "solid"],
              display: fn
                "none" -> "None (TypeScript RPC only)"
                "react" -> "React"
                "vue" -> "Vue"
                "svelte" -> "Svelte"
                "solid" -> "SolidJS"
              end,
              default: "none"
            )
            |> case do
              "none" -> nil
              framework -> framework
            end
          end

        value ->
          value
      end
    end

    # Returns the bundler and whether the next-steps notice should say how to
    # get Vite. Vite is only offered when phoenix_vite's config exists: without
    # it, a Vite chosen at the prompt always fails (see `validate_vite_setup/3`).
    defp resolve_bundler(igniter, framework, yes?) do
      bundler = Keyword.get(igniter.args.options, :bundler)

      cond do
        is_nil(framework) ->
          {"esbuild", false}

        bundler != nil ->
          {bundler, false}

        yes? ->
          {"esbuild", false}

        Igniter.exists?(igniter, "assets/vite.config.mjs") ->
          bundler =
            Igniter.Util.IO.select(
              "Which bundler would you like to use?",
              ["esbuild", "vite"],
              display: fn
                "esbuild" -> "esbuild (Phoenix default)"
                "vite" -> "Vite"
              end,
              default: "esbuild"
            )

          {bundler, false}

        true ->
          {"esbuild", true}
      end
    end

    # Bun only runs the esbuild setup's installs, so it's only asked for there.
    defp resolve_package_manager(igniter, framework, bundler, yes?) do
      case Keyword.get(igniter.args.options, :bun) do
        nil ->
          if yes? or is_nil(framework) or bundler != "esbuild",
            do: false,
            else: Igniter.Util.IO.yes?("Use Bun instead of npm?")

        value ->
          value
      end
    end

    # An explicit `--inertia` is kept, so `validate_inertia_constraints/4` can
    # report a combination it doesn't support; it's only asked for where it applies.
    defp resolve_inertia(igniter, framework, bundler, yes?) do
      inertia = Keyword.get(igniter.args.options, :inertia)

      cond do
        inertia == true ->
          true

        is_nil(framework) ->
          false

        framework == "solid" ->
          false

        bundler == "vite" ->
          false

        inertia != nil ->
          inertia

        yes? ->
          false

        true ->
          Igniter.Util.IO.yes?("Use Inertia.js for server-side rendering?")
      end
    end

    # `--bundler` only applies to a framework's setup; without a framework
    # (none given, or "None" at the prompt) it would be silently ignored.
    defp validate_bundler_needs_framework(igniter, nil) do
      if Keyword.get(igniter.args.options, :bundler) do
        Igniter.add_issue(
          igniter,
          "--bundler needs a framework: pass --framework too, or leave --bundler out."
        )
      else
        igniter
      end
    end

    defp validate_bundler_needs_framework(igniter, _framework), do: igniter

    defp validate_inertia_constraints(igniter, framework, bundler, use_inertia) do
      cond do
        use_inertia and is_nil(framework) ->
          Igniter.add_issue(igniter, "Inertia requires a framework to be specified.")

        use_inertia and framework == "solid" ->
          Igniter.add_issue(igniter, "Solid is not currently supported with Inertia.")

        use_inertia and bundler == "vite" ->
          Igniter.add_issue(igniter, "Inertia currently only supports esbuild.")

        true ->
          igniter
      end
    end

    # phoenix_vite is added by `installs` in `info/2`, which only sees the command
    # line, so `--bundler vite` with a framework picked at the prompt finds no
    # `assets/vite.config.mjs`.
    defp validate_vite_setup(igniter, framework, "vite") do
      if Igniter.exists?(igniter, "assets/vite.config.mjs") do
        igniter
      else
        Igniter.add_issue(
          igniter,
          "Vite needs phoenix_vite, which the installer only adds when the bundler is " <>
            "given on the command line. Rerun with " <>
            "`mix igniter.install ash_typescript --framework #{framework} --bundler vite`."
        )
      end
    end

    defp validate_vite_setup(igniter, _framework, _bundler), do: igniter

    # -- Framework dispatch --

    defp setup_framework(igniter, _app_name, _web_module, nil, _bundler, _use_bun, _use_inertia) do
      igniter
    end

    defp setup_framework(igniter, app_name, web_module, framework, bundler, use_bun, true) do
      igniter
      |> PackageJson.create_package_json(bundler, framework)
      |> Framework.update_tsconfig(framework)
      |> Inertia.setup(app_name, web_module, bundler, use_bun, framework)
    end

    defp setup_framework(igniter, app_name, web_module, framework, bundler, use_bun, false) do
      igniter
      |> PackageJson.create_package_json(bundler, framework)
      |> Framework.create_index_page(framework)
      |> Framework.update_tsconfig(framework)
      |> setup_bundler(app_name, bundler, use_bun, framework)
      |> Layout.create_spa_root_layout(web_module, bundler, framework)
      |> Layout.create_or_update_page_controller(web_module,
        use_spa_layout: bundler in ["vite", "esbuild"]
      )
      |> Layout.create_index_template(web_module, bundler, framework)
      |> Layout.add_page_index_route(web_module)
    end

    defp setup_bundler(igniter, app_name, "esbuild", use_bun, framework)
         when framework in ["vue", "svelte", "solid"] do
      igniter
      |> Esbuild.create_esbuild_script(framework)
      |> Esbuild.update_esbuild_config_with_script(app_name, use_bun)
      |> Esbuild.update_root_layout_for_esbuild()
    end

    defp setup_bundler(igniter, app_name, "esbuild", use_bun, framework) do
      igniter
      |> Esbuild.update_esbuild_config(app_name, use_bun, framework)
      |> Esbuild.update_root_layout_for_esbuild()
    end

    defp setup_bundler(igniter, _app_name, "vite", _use_bun, framework) do
      Vite.update_vite_config_with_framework(igniter, framework)
    end

    defp setup_bundler(igniter, _app_name, _bundler, _use_bun, _framework), do: igniter

    # -- Core setup --

    defp add_ash_typescript_config(igniter) do
      manifest_module = Igniter.Project.Module.module_name(igniter, "AshTypescriptManifest")

      igniter
      |> Igniter.Project.Config.configure_new(
        "config.exs",
        :ash_typescript,
        [:manifest],
        manifest_module
      )
      |> Igniter.Project.Config.configure_new(
        "config.exs",
        :ash_typescript,
        [:output_file],
        "assets/js/ash_rpc.ts"
      )
      |> Igniter.Project.Config.configure_new(
        "config.exs",
        :ash_typescript,
        [:run_endpoint],
        @default_run_endpoint
      )
      |> Igniter.Project.Config.configure_new(
        "config.exs",
        :ash_typescript,
        [:validate_endpoint],
        @default_validate_endpoint
      )
      |> Igniter.Project.Config.configure_new(
        "config.exs",
        :ash_typescript,
        [:output_field_formatter],
        :camel_case
      )
      |> Igniter.Project.Config.configure_new(
        "config.exs",
        :ash_typescript,
        [:require_tenant_parameters],
        false
      )
      |> Igniter.Project.Config.configure_new(
        "config.exs",
        :ash_typescript,
        [:generate_zod_schemas],
        false
      )
      |> Igniter.Project.Config.configure_new(
        "config.exs",
        :ash_typescript,
        [:generate_phx_channel_rpc_actions],
        false
      )
      |> Igniter.Project.Config.configure_new(
        "config.exs",
        :ash_typescript,
        [:generate_validation_functions],
        true
      )
      |> Igniter.Project.Config.configure_new(
        "config.exs",
        :ash_typescript,
        [:zod_import_path],
        "zod"
      )
      |> Igniter.Project.Config.configure_new(
        "config.exs",
        :ash_typescript,
        [:zod_schema_suffix],
        "ZodSchema"
      )
      |> Igniter.Project.Config.configure_new(
        "config.exs",
        :ash_typescript,
        [:generate_valibot_schemas],
        false
      )
      |> Igniter.Project.Config.configure_new(
        "config.exs",
        :ash_typescript,
        [:valibot_import_path],
        "valibot"
      )
      |> Igniter.Project.Config.configure_new(
        "config.exs",
        :ash_typescript,
        [:valibot_schema_suffix],
        "ValibotSchema"
      )
      |> Igniter.Project.Config.configure_new(
        "config.exs",
        :ash_typescript,
        [:phoenix_import_path],
        "phoenix"
      )
    end

    defp rpc_profile_module(igniter),
      do: Igniter.Project.Module.module_name(igniter, "RpcProfile")

    # A profile of the app's own, with one switch that shows developers what clients
    # aren't told. An existing profile is the app's: it gets no switch.
    defp create_rpc_profile(igniter, app_name) do
      profile_module = rpc_profile_module(igniter)
      {exists?, igniter} = Igniter.Project.Module.module_exists(igniter, profile_module)

      if exists? do
        igniter
      else
        igniter
        |> Igniter.Project.Module.create_module(profile_module, """
        @moduledoc \"\"\"
        The settings of the RPC endpoints, for the RPC controller and typed queries.
        See `AshRpc.Profile` for every callback.
        \"\"\"

        use AshTypescript.RpcProfile

        # Sends clients what an error otherwise leaves out: hints for developers, policy
        # breakdowns and the messages of exceptions. Only on in config/dev.exs.
        @debug_errors? Application.compile_env(:#{app_name}, :rpc_debug_errors?, false)

        @impl AshRpc.Profile
        def show_error_details?, do: @debug_errors?

        @impl AshRpc.Profile
        def show_policy_breakdowns?, do: @debug_errors?

        @impl AshRpc.Profile
        def show_raised_errors?, do: @debug_errors?
        """)
        |> Igniter.Project.Config.configure_new(
          "dev.exs",
          app_name,
          [:rpc_debug_errors?],
          true
        )
      end
    end

    defp create_manifest_module(igniter, app_name) do
      manifest_module = Igniter.Project.Module.module_name(igniter, "AshTypescriptManifest")
      profile = inspect(rpc_profile_module(igniter))

      {exists?, igniter} = Igniter.Project.Module.module_exists(igniter, manifest_module)

      if exists? do
        Igniter.add_notice(
          igniter,
          "#{inspect(manifest_module)} already exists. Add `rpc_profile: #{profile}` to it, " <>
            "unless it has one, so typed queries run with that RPC profile, and pass " <>
            "#{profile} to AshRpc.Plug and AshRpc.Channel where you use them."
        )
      else
        Igniter.Project.Module.create_module(
          igniter,
          manifest_module,
          "use AshTypescript.Manifest, otp_app: :#{app_name}, rpc_profile: #{profile}"
        )
      end
    end

    defp create_rpc_controller(igniter, web_module) do
      clean_web_module = web_module |> to_string() |> String.replace_prefix("Elixir.", "")
      profile = inspect(rpc_profile_module(igniter))

      controller_content = """
      defmodule #{clean_web_module}.AshTypescriptRpcController do
        use #{clean_web_module}, :controller

        def run(conn, _params), do: AshRpc.Plug.run(conn, #{profile})

        def validate(conn, _params), do: AshRpc.Plug.validate(conn, #{profile})
      end
      """

      web_folder = Macro.underscore(clean_web_module)

      controller_path =
        Path.join(["lib", web_folder, "controllers", "ash_typescript_rpc_controller.ex"])

      Igniter.create_new_file(igniter, controller_path, controller_content, on_exists: :warning)
    end

    # The server routes are always mounted at the default paths: `run_endpoint`
    # and `validate_endpoint` only set the URL the generated client calls.
    defp add_rpc_routes(igniter, web_module) do
      {igniter, router_module} = Igniter.Libs.Phoenix.select_router(igniter)

      with router_module when not is_nil(router_module) <- router_module,
           {:ok, {igniter, source, _zipper}} <-
             Igniter.Project.Module.find_module(igniter, router_module) do
        router_content = Rewrite.Source.get(source, :content)

        routes_to_add =
          []
          |> maybe_add_route(
            router_content,
            "AshTypescriptRpcController, :run",
            "  post \"#{@default_run_endpoint}\", AshTypescriptRpcController, :run"
          )
          |> maybe_add_route(
            router_content,
            "AshTypescriptRpcController, :validate",
            "  post \"#{@default_validate_endpoint}\", AshTypescriptRpcController, :validate"
          )

        if routes_to_add != [] do
          routes_string = Enum.join(Enum.reverse(routes_to_add), "\n") <> "\n"

          Igniter.Libs.Phoenix.append_to_scope(igniter, "/", routes_string,
            arg2: web_module,
            placement: :after
          )
        else
          igniter
        end
      else
        nil ->
          Igniter.add_warning(
            igniter,
            "Could not find router. Please manually add RPC routes."
          )

        {:error, igniter} ->
          Igniter.add_warning(
            igniter,
            "Could not find router. Please manually add RPC routes."
          )
      end
    end

    defp maybe_add_route(routes, router_content, check, route) do
      if String.contains?(router_content, check), do: routes, else: [route | routes]
    end

    # -- Next steps notice --

    defp add_next_steps_notice(igniter, nil, _bundler, _use_inertia, _vite_hint?) do
      Igniter.add_notice(igniter, """
      AshTypescript installed!

      Next Steps:
      1. Configure your domain with the AshTypescript.Rpc extension
      2. Add typescript_rpc configurations for your resources
      3. Generate TypeScript types: mix ash_typescript.codegen
      4. Start using type-safe RPC functions in your frontend!

      Documentation: https://hexdocs.pm/ash_typescript
      """)
    end

    defp add_next_steps_notice(igniter, framework, bundler, use_inertia, vite_hint?) do
      name = framework_display_name(framework)

      notice =
        if use_inertia do
          """
          AshTypescript with #{name} + Inertia.js + #{bundler} installed!

          Next Steps:
          1. Start your Phoenix server: mix phx.server
          2. Visit http://localhost:4000/ash-typescript
          3. Configure your domain with the AshTypescript.Rpc extension

          Documentation: https://hexdocs.pm/ash_typescript
          Inertia.js: https://inertiajs.com
          """
        else
          """
          AshTypescript with #{name} + #{bundler} installed!

          Next Steps:
          1. Start your Phoenix server: mix phx.server
          2. Visit http://localhost:4000/ash-typescript
          3. Configure your domain with the AshTypescript.Rpc extension

          Documentation: https://hexdocs.pm/ash_typescript
          """
        end

      notice =
        if vite_hint? and not use_inertia,
          do:
            notice <>
              "\nTo use Vite, rerun with " <>
              "`mix igniter.install ash_typescript --framework #{framework} --bundler vite`.\n",
          else: notice

      Igniter.add_notice(igniter, notice)
    end

    defp framework_display_name("react"), do: "React"
    defp framework_display_name("vue"), do: "Vue"
    defp framework_display_name("svelte"), do: "Svelte"
    defp framework_display_name("solid"), do: "SolidJS"
    defp framework_display_name(other), do: other
  end
else
  defmodule Mix.Tasks.AshTypescript.Install do
    @moduledoc "Installs AshTypescript into a project. Should be called with `mix igniter.install ash_typescript`"

    @shortdoc @moduledoc

    use Mix.Task

    def run(_argv) do
      Mix.shell().error("""
      The task 'ash_typescript.install' requires igniter to be run.

      Please install igniter and try again.

      For more information, see: https://hexdocs.pm/igniter
      """)

      exit({:shutdown, 1})
    end
  end
end
