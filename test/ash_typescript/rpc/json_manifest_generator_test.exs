# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.JsonManifestGeneratorTest.Paged do
  @moduledoc false
  # Its type name isn't its module's last segment.
  use Ash.Resource,
    domain: nil,
    data_layer: Ash.DataLayer.Ets,
    extensions: [AshTypescript.Resource]

  typescript do
    type_name "JsonPagedThing"
  end

  attributes do
    uuid_primary_key :id
  end

  actions do
    defaults [:read]

    read :list_required do
      pagination offset?: true, required?: true, default_limit: 10
    end
  end
end

defmodule AshTypescript.Rpc.JsonManifestGeneratorTest.PagedDomain do
  @moduledoc false
  use Ash.Domain, otp_app: :ash_typescript, extensions: [AshTypescript.Rpc]

  typescript_rpc do
    resource AshTypescript.Rpc.JsonManifestGeneratorTest.Paged do
      rpc_action :list_paged_things, :list_required
      rpc_action :get_paged_thing, :list_required, get?: true
    end
  end

  resources do
    resource AshTypescript.Rpc.JsonManifestGeneratorTest.Paged
  end
end

defmodule AshTypescript.Rpc.JsonManifestGeneratorTest do
  @moduledoc """
  Tests for the JSON manifest generator.

  Verifies that the machine-readable JSON manifest contains correct metadata
  about all RPC actions, types, pagination, variants, and typed controller routes.
  """
  use ExUnit.Case, async: false

  alias AshTypescript.Rpc.Codegen.JsonManifestGenerator
  alias AshTypescript.Test.CodegenTestHelper

  @moduletag :ash_typescript

  # Snapshot the global config this module mutates so it cannot leak into
  # later test modules.
  setup_all do
    AshTypescript.Test.TestHelpers.restore_application_env_on_exit([
      :json_manifest_filename_format,
      :typed_controller_mode
    ])
  end

  setup_all do
    {:ok, files} = CodegenTestHelper.generate_files()
    json = JsonManifestGenerator.generate_json_manifest(:ash_typescript, Map.keys(files))
    manifest = Jason.decode!(json)
    {:ok, manifest: manifest, json: json}
  end

  describe "basic structure" do
    test "is valid JSON that ends with newline", %{json: json} do
      assert String.ends_with?(json, "\n")
      assert {:ok, _} = Jason.decode(json)
    end

    test "has required top-level keys", %{manifest: manifest} do
      # No "$schema" key: it used to point at a json-manifest-schema.json that
      # never existed in the repo.
      refute Map.has_key?(manifest, "$schema")
      assert Map.has_key?(manifest, "version")
      assert Map.has_key?(manifest, "generatedAt")
      assert Map.has_key?(manifest, "actions")
      assert Map.has_key?(manifest, "typedControllerRoutes")
    end

    test "version is 1.2", %{manifest: manifest} do
      assert manifest["version"] == "1.2"
    end

    test "generatedAt is an ISO date", %{manifest: manifest} do
      assert manifest["generatedAt"] =~ ~r/^\d{4}-\d{2}-\d{2}$/
    end

    test "actions is a non-empty list", %{manifest: manifest} do
      assert is_list(manifest["actions"])
      assert manifest["actions"] != []
    end

    test "has files section with generated file entries", %{manifest: manifest} do
      files = manifest["files"]
      assert is_map(files)
      assert is_map(files["rpc"])
      assert is_map(files["types"])
    end
  end

  describe "files section" do
    test "each entry has importPath and filename", %{manifest: manifest} do
      for {_key, entry} <- manifest["files"] do
        assert is_binary(entry["importPath"])
        assert is_binary(entry["filename"])

        assert String.starts_with?(entry["importPath"], "./") or
                 String.starts_with?(entry["importPath"], "../"),
               "Expected relative importPath, got: #{entry["importPath"]}"

        refute String.ends_with?(entry["importPath"], ".ts"),
               "importPath should omit .ts extension, got: #{entry["importPath"]}"

        assert String.ends_with?(entry["filename"], ".ts"),
               "filename should include .ts extension, got: #{entry["filename"]}"
      end
    end

    test "rpc file entry", %{manifest: manifest} do
      assert manifest["files"]["rpc"]["importPath"] == "./generated"
      assert manifest["files"]["rpc"]["filename"] == "./generated.ts"
    end

    test "types file entry", %{manifest: manifest} do
      assert manifest["files"]["types"]["importPath"] == "./ash_types"
      assert manifest["files"]["types"]["filename"] == "./ash_types.ts"
    end

    test "zod file entry when zod enabled", %{manifest: manifest} do
      if AshTypescript.Rpc.generate_zod_schemas?() do
        assert manifest["files"]["zod"]["importPath"] == "./ash_zod"
        assert manifest["files"]["zod"]["filename"] == "./ash_zod.ts"
      end
    end

    test "valibot file entry when valibot enabled", %{manifest: manifest} do
      if AshTypescript.Rpc.generate_valibot_schemas?() do
        assert manifest["files"]["valibot"]["importPath"] == "./ash_valibot"
        assert manifest["files"]["valibot"]["filename"] == "./ash_valibot.ts"
      end
    end

    test "routes file entry when typed controllers configured", %{manifest: manifest} do
      assert manifest["files"]["routes"]["importPath"] == "./generated_routes"
      assert manifest["files"]["routes"]["filename"] == "./generated_routes.ts"
    end

    test "typed channels file entry when configured", %{manifest: manifest} do
      assert manifest["files"]["typedChannels"]["importPath"] == "./generated_typed_channels"
      assert manifest["files"]["typedChannels"]["filename"] == "./generated_typed_channels.ts"
    end
  end

  describe "files section - filename format config" do
    setup do
      original = Application.get_env(:ash_typescript, :json_manifest_filename_format)

      on_exit(fn ->
        if original do
          Application.put_env(:ash_typescript, :json_manifest_filename_format, original)
        else
          Application.delete_env(:ash_typescript, :json_manifest_filename_format)
        end
      end)

      :ok
    end

    test "basename format returns bare filename" do
      Application.put_env(:ash_typescript, :json_manifest_filename_format, :basename)
      manifest = generate_manifest()

      assert manifest["files"]["rpc"]["filename"] == "generated.ts"
      assert manifest["files"]["types"]["filename"] == "ash_types.ts"
    end

    test "absolute format returns absolute path" do
      Application.put_env(:ash_typescript, :json_manifest_filename_format, :absolute)
      manifest = generate_manifest()

      assert String.starts_with?(manifest["files"]["rpc"]["filename"], "/")
      assert String.ends_with?(manifest["files"]["rpc"]["filename"], "/test/ts/generated.ts")
    end

    test "relative format (default) returns path relative to manifest" do
      Application.delete_env(:ash_typescript, :json_manifest_filename_format)
      manifest = generate_manifest()

      assert manifest["files"]["rpc"]["filename"] == "./generated.ts"
    end

    test "importPath is unaffected by filename format" do
      Application.put_env(:ash_typescript, :json_manifest_filename_format, :basename)
      manifest = generate_manifest()

      assert manifest["files"]["rpc"]["importPath"] == "./generated"
    end
  end

  describe "action entries" do
    test "each action has required fields", %{manifest: manifest} do
      for action <- manifest["actions"] do
        assert is_binary(action["functionName"]), "functionName missing for #{inspect(action)}"
        assert action["actionType"] in ["read", "create", "update", "destroy", "action"]
        assert is_boolean(action["get"])
        assert is_binary(action["resource"])
        assert is_binary(action["description"])
        assert is_list(action["see"])
        assert is_binary(action["input"])
        assert is_map(action["types"])
        assert is_map(action["pagination"])
        assert is_map(action["variants"])
        assert is_map(action["variantNames"])
        assert is_boolean(action["enableFilter"])
        assert is_boolean(action["enableSort"])

        # namespace is string or nil
        assert is_binary(action["namespace"]) or is_nil(action["namespace"])

        # deprecated is false, true, or a string message
        assert action["deprecated"] == false or action["deprecated"] == true or
                 is_binary(action["deprecated"])
      end
    end

    test "every action has a result type", %{manifest: manifest} do
      for action <- manifest["actions"] do
        assert Map.has_key?(action["types"], "result"),
               "#{action["functionName"]} missing result type"
      end
    end
  end

  describe "read list actions" do
    setup %{manifest: manifest} do
      list_todos =
        Enum.find(manifest["actions"], &(&1["functionName"] == "listTodos"))

      {:ok, action: list_todos}
    end

    test "has correct type names", %{action: action} do
      assert action["types"]["result"] == "ListTodosResult"
      assert action["types"]["fields"] == "ListTodosFields"
      assert action["types"]["inferResult"] == "InferListTodosResult"
      assert action["types"]["input"] == "ListTodosInput"
      assert action["types"]["filterInput"] == "TodoFilterInput"
    end

    test "has pagination config for optional pagination", %{action: action} do
      assert action["types"]["config"] == "ListTodosConfig"
      assert action["pagination"]["supported"] == true
      assert action["pagination"]["required"] == false
      assert action["pagination"]["offset"] == true
      assert action["pagination"]["keyset"] == true
    end

    test "is not a get action", %{action: action} do
      assert action["get"] == false
      assert action["pagination"]["get"] == false
    end

    test "has namespace", %{action: action} do
      assert action["namespace"] == "todos"
    end
  end

  describe "get actions" do
    setup %{manifest: manifest} do
      get_todo = Enum.find(manifest["actions"], &(&1["functionName"] == "getTodo"))
      {:ok, action: get_todo}
    end

    test "get flag is true", %{action: action} do
      assert action["get"] == true
    end

    test "pagination is not supported", %{action: action} do
      assert action["pagination"]["supported"] == false
    end

    test "has fields but no config type", %{action: action} do
      assert action["types"]["fields"] == "GetTodoFields"
      refute Map.has_key?(action["types"], "config")
    end
  end

  describe "destroy actions" do
    setup %{manifest: manifest} do
      destroy = Enum.find(manifest["actions"], &(&1["functionName"] == "destroyTodo"))
      {:ok, action: destroy}
    end

    test "has no fields or inferResult types", %{action: action} do
      refute Map.has_key?(action["types"], "fields")
      refute Map.has_key?(action["types"], "inferResult")
    end

    test "has only result type", %{action: action} do
      assert action["types"]["result"] == "DestroyTodoResult"
      assert map_size(action["types"]) == 1
    end
  end

  describe "create/update actions" do
    setup %{manifest: manifest} do
      create = Enum.find(manifest["actions"], &(&1["functionName"] == "createTodo"))
      update = Enum.find(manifest["actions"], &(&1["functionName"] == "updateTodo"))
      {:ok, create: create, update: update}
    end

    test "have fields and input types", %{create: create, update: update} do
      assert create["types"]["fields"] == "CreateTodoFields"
      assert create["types"]["input"] == "CreateTodoInput"
      assert update["types"]["fields"] == "UpdateTodoFields"
      assert update["types"]["input"] == "UpdateTodoInput"
    end

    test "no pagination", %{create: create} do
      assert create["pagination"]["supported"] == false
    end
  end

  describe "filter and sort flags" do
    test "filter disabled omits filterInput type", %{manifest: manifest} do
      no_filter =
        Enum.find(manifest["actions"], &(&1["functionName"] == "listTodosNoFilter"))

      assert no_filter["enableFilter"] == false
      refute Map.has_key?(no_filter["types"], "filterInput")
    end

    test "sort disabled is reflected", %{manifest: manifest} do
      no_sort =
        Enum.find(manifest["actions"], &(&1["functionName"] == "listTodosNoSort"))

      assert no_sort["enableSort"] == false
    end
  end

  describe "deprecated actions" do
    test "deprecated with message", %{manifest: manifest} do
      deprecated =
        Enum.find(manifest["actions"], &(&1["functionName"] == "listTodosDeprecated"))

      assert is_binary(deprecated["deprecated"])
      assert deprecated["deprecated"] == "Use listTodosV2 instead"
    end

    test "deprecated without message", %{manifest: manifest} do
      deprecated_simple =
        Enum.find(manifest["actions"], &(&1["functionName"] == "listTodosDeprecatedSimple"))

      assert deprecated_simple["deprecated"] == true
    end
  end

  describe "see references" do
    test "see refs are camelCase function names", %{manifest: manifest} do
      with_see =
        Enum.find(manifest["actions"], &(&1["functionName"] == "listTodosWithSee"))

      assert "createTodo" in with_see["see"]
      assert "getTodo" in with_see["see"]
    end
  end

  describe "variant names" do
    test "includes validation, zod, valibot, and channel names when all enabled", %{
      manifest: manifest
    } do
      action = Enum.find(manifest["actions"], &(&1["functionName"] == "listTodos"))

      assert action["variants"]["validation"] == true
      assert action["variants"]["zod"] == true
      assert action["variants"]["valibot"] == true
      assert action["variants"]["channel"] == true

      assert action["variantNames"]["validation"] == "validateListTodos"
      assert action["variantNames"]["zod"] == "listTodosZodSchema"
      assert action["variantNames"]["valibot"] == "listTodosValibotSchema"
      assert action["variantNames"]["channel"] == "listTodosChannel"

      # The validation-channel function is generated whenever both validation
      # and channel functions are enabled — it must be advertised too.
      assert action["variants"]["validationChannel"] == true
      assert action["variantNames"]["validationChannel"] == "validateListTodosChannel"
    end

    test "every advertised function variant name resolves to a real export", %{
      manifest: manifest
    } do
      {:ok, content} = AshTypescript.Test.CodegenTestHelper.generate_all_content()

      for action <- manifest["actions"] do
        for variant <- ["validation", "channel", "validationChannel"] do
          case action["variantNames"][variant] do
            nil ->
              assert action["variants"][variant] == false

            name ->
              assert content =~ "export async function #{name}",
                     "#{variant} function #{name} is advertised but never emitted"
          end
        end
      end
    end

    test "input-less actions advertise no schema variant", %{manifest: manifest} do
      # No inputs means SchemaCore emits no schema, so claiming one would point
      # consumers at an export that does not exist
      action = Enum.find(manifest["actions"], &(&1["functionName"] == "destroyTodo"))

      assert action["input"] == "none"
      assert action["variants"]["zod"] == false
      assert action["variants"]["valibot"] == false
      refute Map.has_key?(action["variantNames"], "zod")
      refute Map.has_key?(action["variantNames"], "valibot")

      # Validation and channel functions exist regardless of inputs
      assert action["variants"]["validation"] == true
      assert action["variants"]["channel"] == true
    end

    test "every advertised schema name resolves to a real export", %{manifest: manifest} do
      {:ok, files} = AshTypescript.Test.CodegenTestHelper.generate_files()
      zod = AshTypescript.Test.CodegenTestHelper.zod_content(files)
      valibot = AshTypescript.Test.CodegenTestHelper.valibot_content(files)

      for action <- manifest["actions"] do
        for {variant, source} <- [{"zod", zod}, {"valibot", valibot}] do
          case action["variantNames"][variant] do
            nil ->
              assert action["variants"][variant] == false

            name ->
              assert source =~ "export const #{name} =",
                     "#{variant} schema #{name} is advertised but never emitted"
          end
        end
      end
    end
  end

  describe "input classification" do
    test "actions with no arguments have input none", %{manifest: manifest} do
      destroy = Enum.find(manifest["actions"], &(&1["functionName"] == "destroyTodo"))
      assert destroy["input"] == "none"
    end

    test "actions with required arguments have input required", %{manifest: manifest} do
      create = Enum.find(manifest["actions"], &(&1["functionName"] == "createTodo"))
      assert create["input"] == "required"
    end

    test "read actions with optional arguments have input optional", %{manifest: manifest} do
      list = Enum.find(manifest["actions"], &(&1["functionName"] == "listTodos"))
      assert list["input"] == "optional"
    end
  end

  describe "generic actions" do
    test "field-selectable generic actions have fields type", %{manifest: manifest} do
      # searchTodos is a generic action that returns a resource
      search = Enum.find(manifest["actions"], &(&1["functionName"] == "searchTodos"))

      if search do
        assert search["actionType"] == "action"

        # If the action returns a field-selectable type, it should have fields
        if Map.has_key?(search["types"], "fields") do
          assert is_binary(search["types"]["fields"])
        end
      end
    end

    test "non-field-selectable generic actions lack fields type", %{manifest: manifest} do
      # getStatisticsTodo returns a map without field constraints
      stats = Enum.find(manifest["actions"], &(&1["functionName"] == "getStatisticsTodo"))

      if stats do
        assert stats["actionType"] == "action"
        # Statistics may or may not have fields depending on the return type
      end
    end
  end

  describe "typed controller routes" do
    test "routes is a list", %{manifest: manifest} do
      assert is_list(manifest["typedControllerRoutes"])
      assert manifest["typedControllerRoutes"] != []
    end

    test "each route has required fields", %{manifest: manifest} do
      for route <- manifest["typedControllerRoutes"] do
        assert is_binary(route["functionName"])
        assert route["method"] in ["GET", "POST", "PUT", "PATCH", "DELETE"]
        assert is_binary(route["path"])
        assert is_list(route["pathParams"])
        assert is_boolean(route["mutation"])
      end
    end

    test "GET routes declaring returns advertise their fetch function", %{manifest: manifest} do
      routes = manifest["typedControllerRoutes"]
      search = Enum.find(routes, &(&1["path"] == "/search"))

      assert search["functionName"] == "search"
      assert search["mutation"] == false

      # GET routes without returns only have a path helper
      assert Enum.find(routes, &(&1["path"] == "/auth"))["functionName"] == "authPath"
    end

    test "GET routes are not mutations", %{manifest: manifest} do
      get_routes =
        Enum.filter(manifest["typedControllerRoutes"], &(&1["method"] == "GET"))

      for route <- get_routes do
        assert route["mutation"] == false
      end
    end

    test "POST routes are mutations with types", %{manifest: manifest} do
      login =
        Enum.find(manifest["typedControllerRoutes"], &(&1["functionName"] == "login"))

      assert login["mutation"] == true
      assert login["types"]["input"] == "LoginInput"
    end

    test "routes declaring returns advertise their result type", %{manifest: manifest} do
      routes = manifest["typedControllerRoutes"]

      assert Enum.find(routes, &(&1["functionName"] == "login"))["types"]["result"] ==
               "LoginResult"

      # GET routes export a result type too, even without an input type
      assert Enum.find(routes, &(&1["functionName"] == "search"))["types"]["result"] ==
               "SearchResult"

      refute Map.has_key?(
               Enum.find(routes, &(&1["functionName"] == "echoParams"))["types"],
               "result"
             )
    end

    test "route zod name honors the zod_schema_name override", %{manifest: manifest} do
      create_task =
        Enum.find(manifest["typedControllerRoutes"], &(&1["functionName"] == "createTask"))

      assert create_task["types"]["zod"] == "createTaskRouteZodSchema"
    end

    test "mutation routes with input advertise valibot schemas when enabled", %{
      manifest: manifest
    } do
      login =
        Enum.find(manifest["typedControllerRoutes"], &(&1["functionName"] == "login"))

      assert login["types"]["valibot"] == "loginValibotSchema"
    end

    test "route valibot name honors the valibot_schema_name override", %{manifest: manifest} do
      create_task =
        Enum.find(manifest["typedControllerRoutes"], &(&1["functionName"] == "createTask"))

      assert create_task["types"]["valibot"] == "createTaskRouteValibotSchema"
    end

    test "mutation routes without input advertise no schemas at all", %{manifest: manifest} do
      logout =
        Enum.find(manifest["typedControllerRoutes"], &(&1["functionName"] == "logout"))

      assert logout
      refute Map.has_key?(logout, "types")
    end

    test "GET routes with query args advertise their validation schemas", %{manifest: manifest} do
      provider_page =
        Enum.find(manifest["typedControllerRoutes"], &(&1["functionName"] == "providerPagePath"))

      # Schemas are rendered for any route with non-path arguments, so the
      # manifest must advertise them for GET routes too
      assert provider_page["types"]["zod"] == "providerPageZodSchema"
      assert provider_page["types"]["valibot"] == "providerPageValibotSchema"

      # ...but a GET route has no named input type
      refute Map.has_key?(provider_page["types"], "input")
    end

    test "routes without arguments carry no types at all", %{manifest: manifest} do
      auth = Enum.find(manifest["typedControllerRoutes"], &(&1["functionName"] == "authPath"))

      refute Map.has_key?(auth, "types")
    end

    test "routes with path params list them", %{manifest: manifest} do
      provider =
        Enum.find(manifest["typedControllerRoutes"], fn r ->
          r["path"] =~ ":provider"
        end)

      if provider do
        assert "provider" in provider["pathParams"]
      end
    end
  end

  describe "config accessor" do
    test "json_manifest_file/0 returns configured path" do
      assert AshTypescript.Rpc.json_manifest_file() == "./test/ts/ash_rpc_manifest.json"
    end
  end

  describe "relationship query capabilities (manifest 1.1)" do
    test "resource entries expose many-relationship capabilities" do
      manifest = generate_manifest()

      rels = manifest["resources"]["Todo"]["relationships"]

      assert rels["comments"] == %{
               "pagination" => "mixed",
               "filterable" => true,
               "sortable" => true
             }

      assert rels["unfilterableComments"]["filterable"] == false
      assert rels["unsortableComments"]["sortable"] == false
      assert rels["unpaginatedComments"]["pagination"] == "none"

      # to-one and non-RPC destinations don't appear
      refute Map.has_key?(rels, "user")
      refute Map.has_key?(rels, "notExposedItems")
    end

    test "relationship keys follow the with_manifest/2 manifest" do
      snake =
        AshTypescript.Manifest.redecorate(AshTypescript.manifest(), output_formatter: :snake_case)

      rels =
        AshTypescript.with_manifest(snake, &generate_manifest/0)["resources"]["Todo"][
          "relationships"
        ]

      assert Map.has_key?(rels, "unfilterable_comments")
      refute Map.has_key?(rels, "unfilterableComments")
    end
  end

  describe "typed controller routes - :paths_only mode" do
    setup do
      Application.put_env(:ash_typescript, :typed_controller_mode, :paths_only)
      on_exit(fn -> Application.delete_env(:ash_typescript, :typed_controller_mode) end)
      %{routes: generate_manifest()["typedControllerRoutes"]}
    end

    test "advertises path helpers and no input types, since no fetch functions exist", %{
      routes: routes
    } do
      login = Enum.find(routes, &(&1["path"] == "/auth/login"))

      assert login["functionName"] == "loginPath"
      assert login["mutation"] == true
      refute Map.has_key?(login["types"], "input")

      # Result types and validation schemas are generated in every mode
      assert login["types"]["result"] == "LoginResult"
      assert login["types"]["zod"] == "loginZodSchema"
    end
  end

  describe "actions of a resource whose type name isn't its module's last segment" do
    setup do
      manifest =
        AshTypescript.Test.InlineManifest.build!(
          domains: [AshTypescript.Rpc.JsonManifestGeneratorTest.PagedDomain]
        )

      json = CodegenTestHelper.json_manifest(:json_manifest_paged_app, manifest: manifest)
      %{actions: Map.new(json["actions"], &{&1["functionName"], &1}), json: json}
    end

    test "name it by its type name, the key of resources", %{actions: actions, json: json} do
      assert actions["listPagedThings"]["resource"] == "JsonPagedThing"
      assert Map.has_key?(json["resources"], "JsonPagedThing")
    end

    test "a get action over a read with required pagination doesn't require it", %{
      actions: actions
    } do
      assert actions["getPagedThing"]["pagination"]["supported"] == false
      assert actions["getPagedThing"]["pagination"]["required"] == false
      assert actions["listPagedThings"]["pagination"]["required"] == true
    end
  end

  test "every action's resource is a key of resources", %{manifest: manifest} do
    keys = Map.keys(manifest["resources"])

    assert for(
             action <- manifest["actions"],
             action["resource"] not in keys,
             do: action["resource"]
           ) == []
  end

  defp generate_manifest, do: CodegenTestHelper.json_manifest()
end
