# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Test.TsActionCallExtractorTest do
  use ExUnit.Case, async: true
  alias AshTypescript.Test.TsActionCallExtractor

  describe "extract_calls/1" do
    test "extracts simple function call with basic config" do
      ts_code = """
      await createTodo({
        input: {title: "Test"},
        fields: ["id", "title"]
      });
      """

      result = TsActionCallExtractor.extract_calls(ts_code)

      assert [call] = result
      assert call.function_name == "createTodo"
      assert call.action_name == "create_todo"
      assert call.config["input"]["title"] == "Test"
      assert call.config["fields"] == ["id", "title"]
    end

    test "converts camelCase function names to snake_case action names" do
      ts_code = """
      await getTodoById({fields: ["id"]});
      await readTasksWithMetadata({fields: ["id"]});
      await listTodos({fields: ["id"]});
      """

      result = TsActionCallExtractor.extract_calls(ts_code)

      assert length(result) == 3
      assert Enum.at(result, 0).action_name == "get_todo_by_id"
      assert Enum.at(result, 1).action_name == "read_tasks_with_metadata"
      assert Enum.at(result, 2).action_name == "list_todos"
    end

    test "handles nested objects" do
      ts_code = """
      await createTodo({
        input: {
          title: "Test",
          content: {
            text: {
              id: "1",
              text: "Hello"
            }
          }
        },
        fields: ["id"]
      });
      """

      result = TsActionCallExtractor.extract_calls(ts_code)

      assert [call] = result
      assert call.config["input"]["content"]["text"]["id"] == "1"
      assert call.config["input"]["content"]["text"]["text"] == "Hello"
    end

    test "handles arrays with objects" do
      ts_code = """
      await getTodo({
        fields: [
          "id",
          "title",
          {
            self: {
              args: {prefix: "test_"},
              fields: ["id", "title"]
            }
          }
        ]
      });
      """

      result = TsActionCallExtractor.extract_calls(ts_code)

      assert [call] = result
      fields = call.config["fields"]
      assert "id" in fields
      assert "title" in fields
      assert is_map(Enum.at(fields, 2))
      self_config = Enum.at(fields, 2)["self"]
      assert self_config["args"]["prefix"] == "test_"
    end

    test "handles null values" do
      ts_code = """
      await getTodo({
        input: {},
        fields: [
          "id",
          {
            self: {
              args: {prefix: null},
              fields: ["id"]
            }
          }
        ]
      });
      """

      result = TsActionCallExtractor.extract_calls(ts_code)

      assert [call] = result
      self_config = Enum.at(call.config["fields"], 1)["self"]
      assert self_config["args"]["prefix"] == nil
    end

    test "handles undefined values (converts to null)" do
      ts_code = """
      await getTodo({
        fields: [
          "id",
          {
            self: {
              args: {prefix: undefined},
              fields: ["id"]
            }
          }
        ]
      });
      """

      result = TsActionCallExtractor.extract_calls(ts_code)

      assert [call] = result
      self_config = Enum.at(call.config["fields"], 1)["self"]
      assert self_config["args"]["prefix"] == nil
    end

    test "strips single-line comments" do
      ts_code = """
      await createTodo({
        // This is a comment
        input: {
          title: "Test" // inline comment
        },
        fields: ["id"] // end comment
      });
      """

      result = TsActionCallExtractor.extract_calls(ts_code)

      assert [call] = result
      assert call.config["input"]["title"] == "Test"
      assert call.config["fields"] == ["id"]
    end

    test "keeps // inside a string" do
      ts_code = """
      await listTodos({
        fields: ["id"], // a comment
        filter: { attachments: { has: { url: "https://a.example" } } },
      });
      """

      assert [call] = TsActionCallExtractor.extract_calls(ts_code)

      assert call.config["filter"] == %{
               "attachments" => %{"has" => %{"url" => "https://a.example"}}
             }
    end

    test "extracts calls after a non-ASCII character" do
      ts_code = """
      // ❌ not this — nor this
      await listTodos({ fields: ["id"] });
      await listTodos({ fields: ["title"] });
      """

      assert [%{config: %{"fields" => ["id"]}}, %{config: %{"fields" => ["title"]}}] =
               TsActionCallExtractor.extract_calls(ts_code)
    end

    test "strips multi-line comments" do
      ts_code = """
      await createTodo({
        /* This is a
           multi-line comment */
        input: {
          title: "Test" /* inline block comment */
        },
        fields: ["id"]
      });
      """

      result = TsActionCallExtractor.extract_calls(ts_code)

      assert [call] = result
      assert call.config["input"]["title"] == "Test"
    end

    test "removes trailing commas" do
      ts_code = """
      await createTodo({
        input: {
          title: "Test",
          status: "pending",
        },
        fields: ["id", "title",],
      });
      """

      result = TsActionCallExtractor.extract_calls(ts_code)

      assert [call] = result
      assert call.config["input"]["title"] == "Test"
      assert call.config["fields"] == ["id", "title"]
    end

    test "removes 'as const' assertions" do
      ts_code = """
      await getTodo({
        fields: ["id", "title"] as const
      });
      """

      result = TsActionCallExtractor.extract_calls(ts_code)

      assert [call] = result
      assert call.config["fields"] == ["id", "title"]
    end

    test "handles strings with special characters" do
      ts_code = """
      await createTodo({
        input: {
          title: "Title with: colon",
          description: "Description with, comma and (parens)",
          notes: "Line 1\\nLine 2"
        },
        fields: ["id"]
      });
      """

      result = TsActionCallExtractor.extract_calls(ts_code)

      assert [call] = result
      assert call.config["input"]["title"] == "Title with: colon"
      assert call.config["input"]["description"] == "Description with, comma and (parens)"
      # JSON parsing converts \n to actual newline
      assert call.config["input"]["notes"] == "Line 1\nLine 2"
    end

    test "handles escaped quotes in strings" do
      ts_code = """
      await createTodo({
        input: {
          title: "Title with \\"escaped\\" quotes"
        },
        fields: ["id"]
      });
      """

      result = TsActionCallExtractor.extract_calls(ts_code)

      assert [call] = result
      assert call.config["input"]["title"] == "Title with \"escaped\" quotes"
    end

    test "handles empty objects and arrays" do
      ts_code = """
      await createTodo({
        input: {},
        fields: []
      });
      """

      result = TsActionCallExtractor.extract_calls(ts_code)

      assert [call] = result
      assert call.config["input"] == %{}
      assert call.config["fields"] == []
    end

    test "handles numbers and booleans" do
      ts_code = """
      await createTodo({
        input: {
          title: "Test",
          count: 42,
          enabled: true,
          disabled: false,
          rating: 3.14
        },
        fields: ["id"]
      });
      """

      result = TsActionCallExtractor.extract_calls(ts_code)

      assert [call] = result
      assert call.config["input"]["count"] == 42
      assert call.config["input"]["enabled"] == true
      assert call.config["input"]["disabled"] == false
      assert call.config["input"]["rating"] == 3.14
    end

    test "extracts multiple calls from same file" do
      ts_code = """
      export const call1 = await createTodo({fields: ["id"]});
      export const call2 = await updateTodo({identity: "123", fields: ["id"]});
      export const call3 = await listTodos({fields: ["id", "title"]});
      """

      result = TsActionCallExtractor.extract_calls(ts_code)

      assert length(result) == 3
      assert Enum.at(result, 0).function_name == "createTodo"
      assert Enum.at(result, 1).function_name == "updateTodo"
      assert Enum.at(result, 2).function_name == "listTodos"
    end

    test "handles metadataFields parameter" do
      ts_code = """
      await readTasksWithMetadata({
        fields: ["id", "title"],
        metadataFields: ["someString", "someNumber"]
      });
      """

      result = TsActionCallExtractor.extract_calls(ts_code)

      assert [call] = result
      assert call.config["fields"] == ["id", "title"]
      assert call.config["metadataFields"] == ["someString", "someNumber"]
    end

    test "handles identity parameter" do
      ts_code = """
      await updateTodo({
        identity: "todo-123",
        input: {title: "Updated"},
        fields: ["id", "title"]
      });
      """

      result = TsActionCallExtractor.extract_calls(ts_code)

      assert [call] = result
      assert call.config["identity"] == "todo-123"
      assert call.config["input"]["title"] == "Updated"
    end

    test "handles deeply nested calculations" do
      ts_code = """
      await getTodo({
        fields: [
          "id",
          {
            self: {
              args: {prefix: "level1_"},
              fields: [
                "title",
                {
                  self: {
                    args: {prefix: "level2_"},
                    fields: [
                      "status",
                      {
                        self: {
                          args: {prefix: "level3_"},
                          fields: ["priority"]
                        }
                      }
                    ]
                  }
                }
              ]
            }
          }
        ]
      });
      """

      result = TsActionCallExtractor.extract_calls(ts_code)

      assert [call] = result
      fields = call.config["fields"]
      level1 = Enum.at(fields, 1)["self"]
      level2 = Enum.at(level1["fields"], 1)["self"]
      level3 = Enum.at(level2["fields"], 1)["self"]

      assert level1["args"]["prefix"] == "level1_"
      assert level2["args"]["prefix"] == "level2_"
      assert level3["args"]["prefix"] == "level3_"
      assert level3["fields"] == ["priority"]
    end

    test "handles union type field selection" do
      ts_code = """
      await getTodo({
        fields: [
          "id",
          {
            content: [
              "note",
              {
                text: ["id", "text", "wordCount"]
              }
            ]
          }
        ]
      });
      """

      result = TsActionCallExtractor.extract_calls(ts_code)

      assert [call] = result
      content_fields = Enum.at(call.config["fields"], 1)["content"]
      assert "note" in content_fields
      text_fields = Enum.find(content_fields, &is_map/1)["text"]
      assert text_fields == ["id", "text", "wordCount"]
    end

    test "extracts all await calls" do
      ts_code = """
      const result1 = await createTodo({fields: ["id"]});
      await updateTodo({identity: "123", fields: ["id"]});
      """

      result = TsActionCallExtractor.extract_calls(ts_code)

      assert length(result) == 2
      assert Enum.at(result, 0).function_name == "createTodo"
      assert Enum.at(result, 1).function_name == "updateTodo"
    end

    test "handles multi-line formatting with various spacing" do
      ts_code = """
      await createTodo(  {
        input:   {
          title:    "Test"  ,
          status  :  "pending"
        }  ,
        fields  :  [  "id"  ,  "title"  ]
      }  )  ;
      """

      result = TsActionCallExtractor.extract_calls(ts_code)

      assert [call] = result
      assert call.config["input"]["title"] == "Test"
      assert call.config["input"]["status"] == "pending"
      assert call.config["fields"] == ["id", "title"]
    end
  end

  describe "const bindings" do
    test "a const bound to a literal is substituted where a call uses it as a value" do
      ts_code = """
      const money: Money = { currency: "NOK", amount: "10.00" };
      const lowId: CustomIdentifier = "a1";
      const minimal = {
        notifications: true, // a comment
        reminderFrequency: null,
      } as const;

      await createTask({
        input: { title: "Priced", price: money, settings: minimal },
        filter: { price: { in: [money, null] }, customId: { greaterThan: lowId } },
        fields: ["id"],
      });
      """

      assert [call] = TsActionCallExtractor.extract_calls(ts_code)

      assert call.config == %{
               "input" => %{
                 "title" => "Priced",
                 "price" => %{"currency" => "NOK", "amount" => "10.00"},
                 "settings" => %{"notifications" => true, "reminderFrequency" => nil}
               },
               "filter" => %{
                 "price" => %{"in" => [%{"currency" => "NOK", "amount" => "10.00"}, nil]},
                 "customId" => %{"greaterThan" => "a1"}
               },
               "fields" => ["id"]
             }
    end

    test "a binding's name in a string or as a key is left as written" do
      ts_code = """
      const money = { amount: "1" };
      await createTask({ input: { money: "price: money, money" }, fields: ["id"] });
      """

      assert [call] = TsActionCallExtractor.extract_calls(ts_code)
      assert call.config["input"] == %{"money" => "price: money, money"}
    end

    test "a const bound to something other than a literal is not substituted" do
      ts_code = """
      const money = makeMoney();
      await createTask({ input: { price: money }, fields: ["id"] });
      """

      assert TsActionCallExtractor.extract_calls(ts_code) == []
    end

    test "a commented-out binding is not used" do
      ts_code = """
      // const price = { amount: "0" };
      const price = { amount: "5" };
      await createTask({ input: { price: price }, fields: ["id"] });
      """

      assert [call] = TsActionCallExtractor.extract_calls(ts_code)
      assert call.config["input"] == %{"price" => %{"amount" => "5"}}
    end

    test "a name bound to two different literals is not substituted" do
      ts_code = """
      async function a() {
        const id = "first";
        await updateTodo({ identity: id, fields: ["id"] });
      }
      async function b() {
        const id = "second";
        await updateTodo({ identity: id, fields: ["id"] });
      }
      """

      assert TsActionCallExtractor.extract_calls(ts_code) == []
    end

    test "a name bound twice to the same literal is substituted" do
      ts_code = """
      const id = "same";
      const id = "same";
      await updateTodo({ identity: id, fields: ["id"] });
      """

      assert [call] = TsActionCallExtractor.extract_calls(ts_code)
      assert call.config["identity"] == "same"
    end

    test "headers whose value is a call are dropped" do
      ts_code = """
      await createTask({
        headers: buildCSRFHeaders(),
        input: { title: "T" },
        fields: ["id"],
        headers: buildCSRFHeaders()
      });
      """

      assert [call] = TsActionCallExtractor.extract_calls(ts_code)
      assert call.config == %{"input" => %{"title" => "T"}, "fields" => ["id"]}
    end

    test "another property whose value is a call is not dropped" do
      ts_code = """
      await createTask({ input: { title: "T", at: Date.now() }, fields: ["id"] });
      """

      assert TsActionCallExtractor.extract_calls(ts_code) == []
    end

    test "a commented-out call is not extracted" do
      ts_code = """
      // await getUserByEmail({ fields: ["id"] });
      await listTodos({ fields: ["id"] });
      """

      assert [%{function_name: "listTodos"}] = TsActionCallExtractor.extract_calls(ts_code)
    end
  end
end
