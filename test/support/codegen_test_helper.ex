# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Test.CodegenTestHelper do
  @moduledoc """
  Test helper that wraps `Orchestrator.generate/2` to provide convenient
  access to generated TypeScript content for tests.
  """

  alias AshTypescript.Codegen.Orchestrator
  alias AshTypescript.Rpc.Codegen.FunctionGenerators.TypedQueries
  alias AshTypescript.Rpc.Codegen.RpcConfigCollector

  @doc """
  Generates all files and concatenates their contents into a single string.

  Files are sorted by path to ensure deterministic ordering. Pass
  `manifest: %Ash.Info.Manifest{}` to generate against that manifest (via
  `AshTypescript.with_manifest/2`), e.g. one from `AshTypescript.Manifest.redecorate/2`
  (which also rebuilds typed controller routes and channel publications).
  """
  def generate_all_content(otp_app \\ :ash_typescript, opts \\ []) do
    case generate_files(otp_app, opts) do
      {:ok, files} ->
        content =
          files
          |> Enum.sort_by(fn {path, _} -> path end)
          |> Enum.map_join("\n", fn {_path, content} -> content end)

        {:ok, content}

      {:error, _} = error ->
        error
    end
  end

  @doc """
  Generates all files and returns the raw `%{path => content}` map.

  Use when tests need to inspect specific files.
  """
  def generate_files(otp_app \\ :ash_typescript, opts \\ []) do
    {manifest, opts} = Keyword.pop(opts, :manifest)

    with_rpc_warnings_disabled(fn ->
      case manifest do
        nil ->
          Orchestrator.generate(otp_app, opts)

        manifest ->
          AshTypescript.with_manifest(manifest, fn -> Orchestrator.generate(otp_app, opts) end)
      end
    end)
  end

  @doc """
  Generates all files (as `generate_files/2`, same options), then the JSON
  manifest over the generated paths, and returns it decoded. Raises when
  generation fails.
  """
  def json_manifest(otp_app \\ :ash_typescript, opts \\ []) do
    {:ok, files} = generate_files(otp_app, opts)

    build = fn ->
      otp_app
      |> AshTypescript.Rpc.Codegen.JsonManifestGenerator.generate_json_manifest(Map.keys(files))
      |> Jason.decode!()
    end

    case Keyword.get(opts, :manifest) do
      nil -> build.()
      manifest -> AshTypescript.with_manifest(manifest, build)
    end
  end

  @doc """
  Extracts the RPC file content from a files map.
  """
  def rpc_content(files) do
    path = Application.get_env(:ash_typescript, :output_file)
    Map.get(files, path, "")
  end

  @doc """
  Extracts the shared types file content from a files map.
  """
  def types_content(files) do
    path = AshTypescript.types_output_file()
    Map.get(files, path, "")
  end

  @doc """
  Extracts the shared Zod file content from a files map.
  """
  def zod_content(files) do
    path = AshTypescript.zod_output_file()
    Map.get(files, path, "")
  end

  @doc """
  Extracts the shared Valibot file content from a files map.
  """
  def valibot_content(files) do
    path = AshTypescript.valibot_output_file()
    Map.get(files, path, "")
  end

  @doc """
  Extracts the routes file content from a files map.
  """
  def routes_content(files) do
    path = AshTypescript.routes_output_file()
    Map.get(files, path, "")
  end

  @doc """
  Extracts the typed channels file content from a files map.
  """
  def typed_channels_content(files) do
    path = AshTypescript.typed_channels_output_file()
    Map.get(files, path, "")
  end

  @doc """
  Generates typed controller content directly (bypassing the Orchestrator).

  Thin passthrough to `AshTypescript.TypedController.Codegen.generate_controller_content/1`.
  Use when tests need to pass custom options like a specific router.
  """
  def generate_controller_content(opts \\ []) do
    AshTypescript.TypedController.Codegen.generate_controller_content(opts)
  end

  @doc """
  Renders only the typed queries section for `manifest`. A full codegen run
  reads the app's domains, which an inline manifest's domains aren't part of.
  """
  def typed_queries_section(manifest) do
    AshTypescript.with_manifest(manifest, fn ->
      AshTypescript.entrypoints()
      |> RpcConfigCollector.get_typed_queries(AshTypescript.action_lookup())
      |> TypedQueries.generate_typed_queries_section([], [])
    end)
  end

  # The default test manifest intentionally includes resources (e.g. NotExposed)
  # that are referenced by RPC resources without being exposed via RPC. Running
  # the orchestrator emits the resulting configuration warnings (the manifest
  # verifier writes them to stderr) on nearly every codegen test, drowning out
  # real output.
  #
  # Capture stderr around the generate call rather than toggling the
  # `warn_on_*` config flags: the flags are process-global and these codegen
  # tests run `async: true`, so a flag toggle races across concurrent tests.
  # Capturing keeps the flags' `true` default intact everywhere (including the
  # real `mix ash_typescript.codegen` task, which doesn't go through this helper),
  # so genuine misconfigurations still surface there.
  defp with_rpc_warnings_disabled(fun) do
    {result, _stderr} = ExUnit.CaptureIO.with_io(:stderr, fun)
    result
  end
end
