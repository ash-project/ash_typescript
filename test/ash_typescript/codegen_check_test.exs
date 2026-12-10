# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.CodegenCheckTest do
  use ExUnit.Case, async: false

  @moduletag :tmp_dir

  # Snapshot the global config this module mutates so it cannot leak into
  # later test modules.
  setup_all do
    AshTypescript.Test.TestHelpers.restore_application_env_on_exit([
      :always_regenerate,
      :enable_namespace_files,
      :json_manifest_file,
      :manifest_file,
      :namespace_output_dir,
      :output_file,
      :routes_output_file,
      :typed_channels_output_file,
      :types_output_file,
      :valibot_output_file,
      :warn_on_missing_rpc_config,
      :warn_on_non_rpc_references,
      :warn_on_unlisted_typed_modules,
      :zod_output_file
    ])
  end

  setup %{tmp_dir: tmp_dir} do
    original_config =
      Map.new(
        ~w[output_file types_output_file zod_output_file valibot_output_file always_regenerate enable_namespace_files namespace_output_dir routes_output_file typed_channels_output_file manifest_file json_manifest_file warn_on_missing_rpc_config warn_on_non_rpc_references warn_on_unlisted_typed_modules]a,
        &{&1, Application.get_env(:ash_typescript, &1)}
      )

    # These tests exercise the real Mix task, whose codegen would otherwise emit
    # the NotExposed RPC-reference and unlisted-fixture warnings on every run (restored via on_exit).
    Application.put_env(:ash_typescript, :warn_on_missing_rpc_config, false)
    Application.put_env(:ash_typescript, :warn_on_non_rpc_references, false)
    Application.put_env(:ash_typescript, :warn_on_unlisted_typed_modules, false)

    output_file = Path.join(tmp_dir, "generated.ts")
    Application.put_env(:ash_typescript, :output_file, output_file)
    Application.put_env(:ash_typescript, :types_output_file, Path.join(tmp_dir, "ash_types.ts"))
    Application.put_env(:ash_typescript, :zod_output_file, Path.join(tmp_dir, "ash_zod.ts"))

    Application.put_env(
      :ash_typescript,
      :valibot_output_file,
      Path.join(tmp_dir, "ash_valibot.ts")
    )

    Application.put_env(
      :ash_typescript,
      :routes_output_file,
      Path.join(tmp_dir, "generated_routes.ts")
    )

    # Every generated artifact must be redirected into tmp_dir, manifests
    # included — otherwise the real test/ts manifests get overwritten with
    # tmp paths and the next `mix test.codegen --check` reports a false diff.
    Application.put_env(:ash_typescript, :manifest_file, Path.join(tmp_dir, "MANIFEST.md"))

    Application.put_env(
      :ash_typescript,
      :json_manifest_file,
      Path.join(tmp_dir, "ash_rpc_manifest.json")
    )

    Application.put_env(
      :ash_typescript,
      :typed_channels_output_file,
      Path.join(tmp_dir, "generated_typed_channels.ts")
    )

    File.write!(output_file, "")

    on_exit(fn ->
      Enum.each(original_config, fn {key, value} ->
        if value do
          Application.put_env(:ash_typescript, key, value)
        else
          Application.delete_env(:ash_typescript, key)
        end
      end)
    end)

    :ok
  end

  describe "single-file output" do
    test "--check raises PendingCodegen when file is stale" do
      assert_raise Ash.Error.Framework.PendingCodegen, fn ->
        Mix.Tasks.AshTypescript.Codegen.run(["--check"])
      end
    end

    test "--check raises PendingCodegen even with always_regenerate enabled" do
      Application.put_env(:ash_typescript, :always_regenerate, true)

      assert_raise Ash.Error.Framework.PendingCodegen, fn ->
        Mix.Tasks.AshTypescript.Codegen.run(["--check"])
      end
    end

    test "--dev --check raises PendingCodegen when always_regenerate is false" do
      Application.put_env(:ash_typescript, :always_regenerate, false)

      assert_raise Ash.Error.Framework.PendingCodegen, fn ->
        Mix.Tasks.AshTypescript.Codegen.run(["--dev", "--check"])
      end
    end

    test "--dev --check silently regenerates when always_regenerate is true" do
      Application.put_env(:ash_typescript, :always_regenerate, true)

      Mix.Tasks.AshTypescript.Codegen.run(["--dev", "--check"])
    end
  end

  describe "manifests" do
    test "--check flags a stale JSON manifest", %{tmp_dir: tmp_dir} do
      # Bring every other artifact up to date so the manifest is the only delta
      Mix.Tasks.AshTypescript.Codegen.run([])

      json_path = Path.join(tmp_dir, "ash_rpc_manifest.json")
      assert File.exists?(json_path)
      File.write!(json_path, ~s({"version": "1.0"}\n))

      assert_raise Ash.Error.Framework.PendingCodegen, fn ->
        Mix.Tasks.AshTypescript.Codegen.run(["--check"])
      end
    end

    test "--check flags a stale Markdown manifest", %{tmp_dir: tmp_dir} do
      Mix.Tasks.AshTypescript.Codegen.run([])

      md_path = Path.join(tmp_dir, "MANIFEST.md")
      assert File.exists?(md_path)
      File.write!(md_path, "# stale\n")

      assert_raise Ash.Error.Framework.PendingCodegen, fn ->
        Mix.Tasks.AshTypescript.Codegen.run(["--check"])
      end
    end

    test "--check passes when only generatedAt differs", %{tmp_dir: tmp_dir} do
      Mix.Tasks.AshTypescript.Codegen.run([])

      json_path = Path.join(tmp_dir, "ash_rpc_manifest.json")
      stale = json_path |> File.read!() |> Jason.decode!()
      File.write!(json_path, Jason.encode!(%{stale | "generatedAt" => "2020-01-01"}))

      # The date stamp changes daily; treating it as a diff would fail CI on any
      # day the manifest was not regenerated
      Mix.Tasks.AshTypescript.Codegen.run(["--check"])

      # ...and the existing stamp is left untouched rather than rewritten
      assert Jason.decode!(File.read!(json_path))["generatedAt"] == "2020-01-01"
    end

    test "the Markdown manifest carries no date, so --check is stable", %{tmp_dir: tmp_dir} do
      Mix.Tasks.AshTypescript.Codegen.run([])

      # Nothing in the Markdown manifest depends on the day it was written, so
      # a later run compares equal byte for byte
      md = tmp_dir |> Path.join("MANIFEST.md") |> File.read!()
      refute md =~ ~r/\d{4}-\d{2}-\d{2}/

      Mix.Tasks.AshTypescript.Codegen.run(["--check"])
    end

    test "--dry-run previews a stale manifest without writing it", %{tmp_dir: tmp_dir} do
      Mix.Tasks.AshTypescript.Codegen.run([])

      md_path = Path.join(tmp_dir, "MANIFEST.md")
      File.write!(md_path, "# stale\n")

      output =
        ExUnit.CaptureIO.capture_io(fn ->
          Mix.Tasks.AshTypescript.Codegen.run(["--dry-run"])
        end)

      assert output =~ md_path
      assert File.read!(md_path) == "# stale\n"
    end
  end

  defmodule MapQueryArgument do
    use AshTypescript.TypedController

    typed_controller do
      module_name AshTypescript.CodegenCheckTest.MapQueryArgumentController

      get :search do
        run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "OK") end

        argument :range, :map,
          constraints: [fields: [from: [type: :integer], to: [type: :integer]]]
      end
    end
  end

  describe "route errors" do
    test "mix ash_typescript.codegen reports a route error as a Mix error" do
      manifest =
        AshTypescript.Test.InlineManifest.build!(
          typed_controllers: [MapQueryArgument],
          typed_channels: []
        )

      AshTypescript.with_manifest(manifest, fn ->
        assert_raise Mix.Error, ~r/Route :search sends the arguments :range in its URL/, fn ->
          Mix.Tasks.AshTypescript.Codegen.run(["--dry-run"])
        end
      end)
    end
  end

  describe "typed channel errors" do
    test "mix ash_typescript.codegen reports a payload type conflict as a Mix error" do
      manifest =
        AshTypescript.Test.InlineManifest.build!(
          typed_controllers: [],
          typed_channels: [
            AshTypescript.Test.TypedChannel.ConflictChannelA,
            AshTypescript.Test.TypedChannel.ConflictChannelB
          ]
        )

      AshTypescript.with_manifest(manifest, fn ->
        assert_raise Mix.Error,
                     ~r/Payload type name conflict detected across typed channels/,
                     fn ->
                       Mix.Tasks.AshTypescript.Codegen.run(["--dry-run"])
                     end
      end)
    end
  end

  describe "multi-file output" do
    setup %{tmp_dir: tmp_dir} do
      Application.put_env(:ash_typescript, :enable_namespace_files, true)
      Application.put_env(:ash_typescript, :namespace_output_dir, tmp_dir)
      :ok
    end

    test "--check raises PendingCodegen when files are stale" do
      assert_raise Ash.Error.Framework.PendingCodegen, fn ->
        Mix.Tasks.AshTypescript.Codegen.run(["--check"])
      end
    end

    test "--check raises PendingCodegen even with always_regenerate enabled" do
      Application.put_env(:ash_typescript, :always_regenerate, true)

      assert_raise Ash.Error.Framework.PendingCodegen, fn ->
        Mix.Tasks.AshTypescript.Codegen.run(["--check"])
      end
    end

    test "--dev --check raises PendingCodegen when always_regenerate is false" do
      Application.put_env(:ash_typescript, :always_regenerate, false)

      assert_raise Ash.Error.Framework.PendingCodegen, fn ->
        Mix.Tasks.AshTypescript.Codegen.run(["--dev", "--check"])
      end
    end

    test "--dev --check silently regenerates when always_regenerate is true" do
      Application.put_env(:ash_typescript, :always_regenerate, true)

      Mix.Tasks.AshTypescript.Codegen.run(["--dev", "--check"])
    end
  end
end
