# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.MixProject do
  use Mix.Project

  @version "0.20.1"

  @description """
  Generate type-safe TypeScript clients directly from your Ash resources and actions, ensuring end-to-end type safety between your backend and frontend.
  """

  def project do
    [
      app: :ash_typescript,
      version: @version,
      elixir: "~> 1.18",
      start_permanent: Mix.env() == :prod,
      elixirc_paths: elixirc_paths(Mix.env()),
      package: package(),
      deps: deps(),
      aliases: aliases(),
      docs: &docs/0,
      description: @description,
      source_url: "https://github.com/ash-project/ash_typescript",
      homepage_url: "https://github.com/ash-project/ash_typescript",
      dialyzer: [
        plt_add_apps: [:mix]
      ],
      usage_rules: usage_rules(),
      consolidate_protocols: Mix.env() != :test,
      test_coverage: test_coverage()
    ]
  end

  # `mix test --cover` measures the library: the installer (out of the
  # threshold's scope by decision; its tests exercise it only partly, through
  # Igniter's test helpers), the modules Spark generates for each DSL section
  # and entity, and the test fixtures in `test/support` are not counted.
  defp test_coverage do
    [
      summary: [threshold: 90],
      ignore_modules: [
        ~r/^AshTypescript\.Installer\./,
        Mix.Tasks.AshTypescript.Install,
        Mix.Tasks.AshTypescript.NpmInstall,
        ~r/^AshTypescript\.TypedController\.Dsl\.TypedController\./,
        ~r/^AshTypescript\.TypedChannel\.Dsl\.TypedChannel\./,
        ~r/^AshTypescript\.Rpc\.TypescriptRpc\./,
        ~r/^AshTypescript\.Manifest\.Dsl\.CustomTypes\./,
        ~r/^AshTypescript\.Resource\.Typescript\./,
        ~r/^AshTypescript\.Test\./,
        ~r/^Inspect\.AshTypescript\.Test\./,
        AshTypescript.TestApp,
        AshDoubleEntry.ULID,
        AshDoubleEntry.ULID.EctoType,
        AshMoney.Types.Money,
        AshMoney.Types.Money.EctoType
      ]
    ]
  end

  # Read by `mix usage_rules.sync` (and its `--check` run in `mix check`):
  # link the usage rules relevant to developing this library into AGENTS.md as
  # `@deps/...` references. App-building rules (phoenix, ash_postgres, Ash
  # migrations/generators) are left out on purpose.
  defp usage_rules do
    [
      file: "AGENTS.md",
      usage_rules: [
        {:ash, link: :at, except: [:migrations, :generating_code]},
        {:spark, link: :at},
        {:igniter, link: :at},
        {:ex_check, link: :at},
        {:usage_rules, link: :at, except: [:otp]}
      ]
    ]
  end

  def cli do
    [
      preferred_envs: [
        "test.codegen": :test,
        "test.codegen_variants": :test,
        "test.agreement": :test,
        "test.test_valibot": :test,
        tidewave: :test
      ]
    ]
  end

  def ash_version(default_version) do
    case System.get_env("ASH_VERSION") do
      nil -> default_version
      "local" -> [path: "../ash", override: true]
      "main" -> [git: "https://github.com/ash-project/ash.git", override: true]
      version -> "~> #{version}"
    end
  end

  def ash_rpc_version do
    case System.get_env("ASH_RPC_VERSION") do
      "local" -> [path: "../ash_rpc", override: true]
      "main" -> [github: "ash-project/ash_rpc", branch: "main", override: true]
      _ -> "~> 0.5.0"
    end
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  def application do
    application(Mix.env())
  end

  defp application(:test) do
    [
      mod: {AshTypescript.TestApp, []},
      extra_applications: [:logger]
    ]
  end

  defp application(_) do
    [
      extra_applications: [:logger]
    ]
  end

  defp package do
    [
      maintainers: [
        "Torkild Kjevik <torkild.kjevik@boitano.no>"
      ],
      licenses: ["MIT"],
      files: ~w(lib .formatter.exs mix.exs README*
        CHANGELOG* documentation usage-rules.md LICENSES priv),
      links: %{
        "GitHub" => "https://github.com/ash-project/ash_typescript",
        "Changelog" => "https://github.com/ash-project/ash_typescript/blob/main/CHANGELOG.md",
        "Discord" => "https://discord.gg/HTHRaaVPUc",
        "Website" => "https://ash-hq.org",
        "Forum" => "https://elixirforum.com/c/elixir-framework-forums/ash-framework-forum",
        "REUSE Compliance" =>
          "https://api.reuse.software/info/github.com/ash-project/ash_typescript"
      }
    ]
  end

  defp docs do
    [
      main: "readme",
      source_ref: "v#{@version}",
      # These name removed and internal functions on purpose.
      skip_undefined_reference_warnings_on: [
        "CHANGELOG.md",
        "documentation/upgrading/upgrading-to-0.20.md",
        "documentation/upgrading/upgrading-to-0.21.md",
        # Their specs name types of the internal AshTypescript.CustomTypes.
        "t:AshTypescript.Manifest.Custom.type_custom/0",
        "AshTypescript.Manifest.Custom.type_alias_names/1",
        "AshTypescript.Manifest.Custom.custom_types/1"
      ],
      # Internal modules and functions that module docs name on purpose:
      # shown as code, not linked.
      skip_code_autolink_to: [
        "AshTypescript.Manifest.PlainData"
      ],
      logo: "logos/small-logo.png",
      extra_section: "GUIDES",
      extras: [
        # Home
        {"README.md", title: "Home"},

        # Getting Started
        "documentation/getting-started/installation.md",
        "documentation/getting-started/first-rpc-action.md",
        "documentation/getting-started/frontend-frameworks.md",

        # Guides
        "documentation/guides/crud-operations.md",
        "documentation/guides/field-selection.md",
        "documentation/guides/querying-data.md",
        "documentation/guides/typed-queries.md",
        "documentation/guides/error-handling.md",
        "documentation/guides/form-validation.md",
        "documentation/guides/typed-controllers.md",
        "documentation/guides/typed-channels.md",

        # Features
        "documentation/features/rpc-action-options.md",
        "documentation/features/phoenix-channels.md",
        "documentation/features/lifecycle-hooks.md",
        "documentation/features/multitenancy.md",
        "documentation/features/action-metadata.md",
        "documentation/features/developer-experience.md",

        # Advanced
        "documentation/advanced/union-types.md",
        "documentation/advanced/embedded-resources.md",
        "documentation/advanced/custom-fetch.md",
        "documentation/advanced/custom-types.md",
        "documentation/advanced/field-name-mapping.md",

        # Reference
        "documentation/reference/configuration.md",
        "documentation/reference/mix-tasks.md",
        "documentation/reference/troubleshooting.md",

        # Upgrading
        "documentation/upgrading/upgrading-to-0.21.md",
        "documentation/upgrading/upgrading-to-0.20.md",

        # DSLs
        {"documentation/dsls/DSL-AshTypescript.Rpc.md",
         search_data: Spark.Docs.search_data_for(AshTypescript.Rpc)},
        {"documentation/dsls/DSL-AshTypescript.Resource.md",
         search_data: Spark.Docs.search_data_for(AshTypescript.Resource)},
        {"documentation/dsls/DSL-AshTypescript.TypedController.md",
         search_data: Spark.Docs.search_data_for(AshTypescript.TypedController.Dsl)},
        {"documentation/dsls/DSL-AshTypescript.TypedChannel.md",
         search_data: Spark.Docs.search_data_for(AshTypescript.TypedChannel.Dsl)},
        {"documentation/dsls/DSL-AshTypescript.Manifest.md",
         search_data: Spark.Docs.search_data_for(AshTypescript.Manifest.Dsl)},

        # About
        "CHANGELOG.md"
      ],
      groups_for_extras: [
        "Getting Started": ~r'documentation/getting-started',
        Guides: ~r'documentation/guides',
        Features: ~r'documentation/features',
        Advanced: ~r'documentation/advanced',
        Reference: ~r'documentation/reference',
        Upgrading: ~r'documentation/upgrading',
        DSLs: ~r'documentation/dsls',
        "About AshTypescript": [
          "CHANGELOG.md"
        ]
      ],
      before_closing_head_tag: fn type ->
        if type == :html do
          """
          <script>
            if (location.hostname === "hexdocs.pm") {
              var script = document.createElement("script");
              script.src = "https://plausible.io/js/script.js";
              script.setAttribute("defer", "defer")
              script.setAttribute("data-domain", "ashhexdocs")
              document.head.appendChild(script);
            }
          </script>
          """
        end
      end
    ]
  end

  # Run "mix help deps" to learn about dependencies.
  defp deps do
    [
      {:ash, ash_version("~> 3.43 and >= 3.43.3")},
      {:ash_rpc, ash_rpc_version()},
      {:phoenix, "~> 1.7"},
      {:ash_postgres, "~> 2.0", only: [:dev, :test]},
      {:git_ops, "~> 2.0", only: [:dev], runtime: false},
      {:spark, "~> 2.0"},
      {:sourceror, "~> 1.7", only: [:dev, :test]},
      {:faker, "~> 0.19", only: :test},
      {:credo, ">= 0.0.0", only: [:dev, :test], runtime: false},
      {:dialyxir, ">= 0.0.0", only: [:dev, :test], runtime: false},
      {:igniter, "~> 0.7", only: [:dev, :test]},
      # Igniter.Test.phx_test_project/1 (installer tests) needs Phx.New.Generator
      {:phx_new, "~> 1.8", only: :test, runtime: false},
      {:ex_doc, "~> 0.37", only: [:dev, :test], runtime: false},
      {:makeup_syntect, "~> 0.1", only: [:dev, :test], runtime: false},
      {:sobelow, ">= 0.0.0", only: [:dev, :test], runtime: false},
      {:picosat_elixir, "~> 0.2", only: [:dev, :test]},
      {:mix_audit, ">= 0.0.0", only: [:dev, :test], runtime: false},
      {:usage_rules, "~> 1.2", only: [:dev]},
      {:tidewave, "~> 0.5", only: [:dev, :test]},
      {:ex_check, "~> 0.12", only: [:dev, :test]},
      {:bandit, "~> 1.0", only: [:dev, :test]},
      {:benchee, "~> 1.3", only: [:dev, :test]}
    ]
  end

  defp aliases do
    [
      "test.codegen": "ash_typescript.codegen",
      "test.codegen_variants": "run -e 'AshTypescript.Test.CodegenVariants.generate!()'",
      "test.agreement": "run -e 'AshTypescript.Test.SelectionAgreement.check!()'",
      "test.compile_generated": "cmd cd test/ts && npm run compileGenerated",
      "test.compile_should_pass": "cmd cd test/ts && npm run compileShouldPass",
      "test.compile_should_fail": "cmd cd test/ts && npm run compileShouldFail",
      "test.test_zod": "cmd cd test/ts && npm run testZod",
      "test.test_valibot": "cmd cd test/ts && npm run testValibot",
      "test.test_channel_hooks": "cmd cd test/ts && npm run testChannelHooks",
      "test.test_rpc_requests": "cmd cd test/ts && npm run testRpcRequests",
      "test.test_route_helpers": "cmd cd test/ts && npm run testRouteHelpers",
      tidewave:
        "run --no-halt -e 'port = String.to_integer(System.get_env(\"TIDEWAVE_PORT\") || \"4012\"); Agent.start(fn -> Bandit.start_link(plug: Tidewave, port: port) end)'",
      sobelow: "sobelow --skip",
      docs: [
        "spark.cheat_sheets",
        "docs",
        "spark.replace_doc_links"
      ],
      sync_usage_rules: ["usage_rules.sync"],
      credo: "credo --strict",
      "spark.formatter":
        "spark.formatter --extensions AshTypescript.Rpc,AshTypescript.Resource,AshTypescript.TypedController.Dsl,AshTypescript.TypedChannel.Dsl,AshTypescript.Manifest.Dsl",
      "spark.cheat_sheets":
        "spark.cheat_sheets --extensions AshTypescript.Rpc,AshTypescript.Resource,AshTypescript.TypedController.Dsl,AshTypescript.TypedChannel.Dsl,AshTypescript.Manifest.Dsl"
    ]
  end
end
