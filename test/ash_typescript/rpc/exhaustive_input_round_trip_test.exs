# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.ExhaustiveInputRoundTripTest do
  @moduledoc """
  One exhaustive create over every input shape of the InputParsing resource:
  ash_typescript's client names (field_names, argument_names and the NewTypes'
  typescript_field_names/0, also checked on the decoration in
  rpc_mapping_source_test.exs) are the input keys the runtime accepts.
  ash_rpc's complex_input_test.exs tests the input parsing itself.
  """
  use ExUnit.Case, async: true

  import Phoenix.ConnTest
  import Plug.Conn

  setup do
    conn =
      build_conn()
      |> put_private(:ash, %{actor: nil})
      |> Ash.PlugHelpers.set_tenant(nil)
      |> assign(:context, %{})

    {:ok, conn: conn}
  end

  describe "comprehensive exhaustive input test" do
    test "creates resource with ALL new field types combined", %{conn: conn} do
      result =
        AshRpc.run_action(AshTypescript.RpcProfile, conn, %{
          "action" => "create_input_parsing",
          "resource" => "InputParsingResource",
          "input" => %{
            # Standard fields
            "userName" => "exhaustive_test_user",
            "emailAddress" => "exhaustive@example.com",
            "displayName" => "Exhaustive Test",
            # DSL mapped fields
            "isActive" => true,
            "hasData" => true,
            "version1" => 99,
            # Typed map
            "settings" => %{
              "notificationEnabled" => true,
              "themeName" => "dark"
            },
            # NewType with field_names
            "stats" => %{
              "totalCount1" => 1000,
              "isComplete" => true
            },
            # Embedded resource
            "profileData" => %{
              "displayName" => "Main Profile",
              "bioText1" => "Main bio",
              "isPublic" => true
            },
            # Array of embedded
            "history" => [
              %{
                "actionName" => "create",
                "timestamp" => "2025-01-01T00:00:00Z",
                "changeCount1" => 1,
                "wasReverted" => false
              }
            ],
            # Union with type_and_value storage
            "content" => %{
              "text" => %{
                "contentType" => "text",
                "body" => "Main content",
                "wordCount1" => 2,
                "isFormatted" => true
              }
            },
            # NEW: Tuple with field_names
            "location" => %{
              "lat1" => 51.5074,
              "lng1" => -0.1278,
              "isVerified" => true
            },
            # NEW: Keyword with field_names
            "preferences" => %{
              "theme1" => "midnight",
              "fontSize" => 18,
              "isDarkMode" => true
            },
            # NEW: Nested typed maps
            "deepSettings" => %{
              "displayName" => "Deep Config",
              "isEnabled1" => true,
              "innerConfig" => %{
                "maxRetries1" => 10,
                "isCached" => true,
                "timeoutMs" => 5000
              }
            },
            # NEW: 3-level embedded nesting
            "nestedProfile" => %{
              "sectionName" => "Exhaustive Section",
              "level1" => true,
              "hasDetails" => true,
              "detailProfile" => %{
                "displayName" => "Deep Detail",
                "bioText1" => "Deep bio",
                "isPublic" => true,
                "followerCount" => 999
              }
            },
            # NEW: Union with map_with_tag storage
            "taggedStatus" => %{
              "inactive" => %{
                "statusType" => "inactive",
                "message" => "Test inactive",
                "isFinal" => true,
                "priority1" => 0
              }
            },
            # NEW: Array of unions
            "attachments" => [
              %{
                "file" => %{
                  "attachmentType" => "file",
                  "filename" => "test.txt",
                  "isPublic1" => true,
                  "sizeBytes1" => 256
                }
              }
            ]
          },
          "fields" => [
            "id",
            "userName",
            "isActive",
            "version1",
            %{"location" => ["lat1", "lng1", "isVerified"]},
            %{"preferences" => ["theme1", "isDarkMode"]},
            %{
              "deepSettings" => [
                "isEnabled1",
                %{"innerConfig" => ["maxRetries1", "isCached"]}
              ]
            },
            %{
              "nestedProfile" => [
                "level1",
                %{"detailProfile" => ["bioText1", "isPublic"]}
              ]
            },
            %{"taggedStatus" => [%{"inactive" => ["isFinal", "priority1"]}]},
            %{"attachments" => [%{"file" => ["filename", "isPublic1"]}]}
          ]
        })

      assert %{"success" => true, "data" => data} = result

      # Verify all new field types
      assert data["userName"] == "exhaustive_test_user"
      assert data["isActive"] == true
      assert data["version1"] == 99

      # Tuple
      assert data["location"]["lat1"] == 51.5074
      assert data["location"]["isVerified"] == true

      # Keyword
      assert data["preferences"]["theme1"] == "midnight"
      assert data["preferences"]["isDarkMode"] == true

      # Nested maps
      assert data["deepSettings"]["isEnabled1"] == true
      assert data["deepSettings"]["innerConfig"]["maxRetries1"] == 10
      assert data["deepSettings"]["innerConfig"]["isCached"] == true

      # 3-level nesting
      assert data["nestedProfile"]["level1"] == true
      assert data["nestedProfile"]["detailProfile"]["bioText1"] == "Deep bio"
      assert data["nestedProfile"]["detailProfile"]["isPublic"] == true

      # map_with_tag union
      assert data["taggedStatus"]["inactive"]["isFinal"] == true
      assert data["taggedStatus"]["inactive"]["priority1"] == 0

      # Array of unions
      [file_att] = data["attachments"]
      assert file_att["file"]["filename"] == "test.txt"
      assert file_att["file"]["isPublic1"] == true
    end
  end
end
