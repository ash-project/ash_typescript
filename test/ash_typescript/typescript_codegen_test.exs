# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.CodegenTest do
  use ExUnit.Case, async: false

  # Snapshot the global config this module mutates so it cannot leak into
  # later test modules.
  setup_all do
    AshTypescript.Test.TestHelpers.restore_application_env_on_exit([:untyped_map_type])
  end

  alias AshTypescript.Codegen

  alias AshTypescript.Test.{Todo, TodoComment, TodoMetadata}

  describe "get_ts_type/2 - basic types" do
    test "converts nil type" do
      assert Codegen.get_ts_type(%{type: nil}) == "null"
    end

    test "converts aggregate types" do
      assert Codegen.get_ts_type(%{type: :count}) == "number"
      assert Codegen.get_ts_type(%{type: :sum}) == "number"
    end

    test "converts string types" do
      assert Codegen.get_ts_type(%{type: Ash.Type.String}) == "string"
      assert Codegen.get_ts_type(%{type: Ash.Type.CiString}) == "string"
    end

    test "converts number types" do
      assert Codegen.get_ts_type(%{type: Ash.Type.Integer}) == "number"
      assert Codegen.get_ts_type(%{type: Ash.Type.Float}) == "number"
      assert Codegen.get_ts_type(%{type: Ash.Type.Decimal}) == "Decimal"
    end

    test "converts boolean type" do
      assert Codegen.get_ts_type(%{type: Ash.Type.Boolean}) == "boolean"
    end

    test "converts UUID types" do
      assert Codegen.get_ts_type(%{type: Ash.Type.UUID}) == "UUID"
      assert Codegen.get_ts_type(%{type: Ash.Type.UUIDv7}) == "UUIDv7"
    end

    test "converts date/time types" do
      assert Codegen.get_ts_type(%{type: Ash.Type.Date}) == "AshDate"
      assert Codegen.get_ts_type(%{type: Ash.Type.Time}) == "Time"
      assert Codegen.get_ts_type(%{type: Ash.Type.DateTime}) == "DateTime"
      assert Codegen.get_ts_type(%{type: Ash.Type.UtcDatetime}) == "UtcDateTime"
      assert Codegen.get_ts_type(%{type: Ash.Type.UtcDatetimeUsec}) == "UtcDateTimeUsec"
      assert Codegen.get_ts_type(%{type: Ash.Type.NaiveDatetime}) == "NaiveDateTime"
    end

    test "converts other basic types" do
      assert Codegen.get_ts_type(%{type: Ash.Type.Binary}) == "Binary"
      assert Codegen.get_ts_type(%{type: Ash.Type.UrlEncodedBinary}) == "UrlEncodedBinary"
      assert Codegen.get_ts_type(%{type: Ash.Type.Term}) == "any"
      assert Codegen.get_ts_type(%{type: Ash.Type.Vector}) == "AshVector"
      assert Codegen.get_ts_type(%{type: Ash.Type.Module}) == "ModuleName"
    end
  end

  describe "get_ts_type/2 - constrained types" do
    test "converts unconstrained atom to string" do
      assert Codegen.get_ts_type(%{type: Ash.Type.Atom, constraints: []}) == "string"
    end

    test "converts constrained atom with one_of to union type" do
      constraints = [one_of: [:pending, :completed]]
      result = Codegen.get_ts_type(%{type: Ash.Type.Atom, constraints: constraints})
      assert result == "\"completed\" | \"pending\""
    end

    test "converts Ash.Type.Enum to union type" do
      result = Codegen.get_ts_type(%{type: AshTypescript.Test.Todo.Status, constraints: []})
      assert result == "\"cancelled\" | \"finished\" | \"ongoing\" | \"pending\""
    end

    test "converts unconstrained map to generic record" do
      result = Codegen.get_ts_type(%{type: Ash.Type.Map, constraints: []})
      assert result == "Record<string, any>"
    end

    test "converts constrained map with fields to typed object" do
      constraints = [
        fields: [
          name: [type: :string, allow_nil?: false],
          age: [type: :integer, allow_nil?: true]
        ]
      ]

      result = Codegen.get_ts_type(%{type: Ash.Type.Map, constraints: constraints})

      assert result ==
               "{name: string, age: number | null, __type: \"TypedMap\", __primitiveFields: \"name\" | \"age\"}"
    end

    test "converts keyword type with fields" do
      constraints = [
        fields: [
          key1: [type: :string, allow_nil?: false],
          key2: [type: :boolean, allow_nil?: true]
        ]
      ]

      result = Codegen.get_ts_type(%{type: Ash.Type.Keyword, constraints: constraints})

      assert result ==
               "{key1: string, key2: boolean | null, __type: \"TypedMap\", __primitiveFields: \"key1\" | \"key2\"}"
    end

    test "converts tuple type with fields" do
      constraints = [
        fields: [
          first: [type: :string, allow_nil?: false],
          second: [type: :integer, allow_nil?: false]
        ]
      ]

      result = Codegen.get_ts_type(%{type: Ash.Type.Tuple, constraints: constraints})

      assert result ==
               "{first: string, second: number, __type: \"TypedMap\", __primitiveFields: \"first\" | \"second\"}"
    end
  end

  describe "get_ts_type/2 - array types" do
    test "converts array of basic types" do
      result = Codegen.get_ts_type(%{type: {:array, Ash.Type.String}, constraints: []})
      assert result == "Array<string>"
    end

    test "converts array with item constraints" do
      result = Codegen.get_ts_type(%{type: {:array, Ash.Type.Integer}, constraints: []})
      assert result == "Array<number>"
    end
  end

  describe "get_ts_type/2 - union types" do
    test "converts empty union to any" do
      constraints = [types: []]
      result = Codegen.get_ts_type(%{type: Ash.Type.Union, constraints: constraints})
      assert result == "{ __type: \"Union\"; __primitiveFields: never; }"
    end

    test "converts union with multiple types" do
      constraints = [
        types: [
          string: [type: :string, constraints: []],
          integer: [type: :integer, constraints: []]
        ]
      ]

      result = Codegen.get_ts_type(%{type: Ash.Type.Union, constraints: constraints})

      assert result ==
               "{ __type: \"Union\"; __primitiveFields: \"string\" | \"integer\"; string?: string; integer?: number; }"
    end

    test "removes duplicate types in union" do
      constraints = [
        types: [
          string1: [type: :string, constraints: []],
          string2: [type: :string, constraints: []],
          integer: [type: :integer, constraints: []]
        ]
      ]

      result = Codegen.get_ts_type(%{type: Ash.Type.Union, constraints: constraints})

      assert result ==
               "{ __type: \"Union\"; __primitiveFields: \"string1\" | \"string2\" | \"integer\"; string1?: string; string2?: string; integer?: number; }"
    end
  end

  describe "get_ts_type/2 - struct types" do
    test "converts struct with fields to typed object" do
      constraints = [
        fields: [
          name: [type: :string, allow_nil?: false],
          active: [type: :boolean, allow_nil?: true]
        ]
      ]

      result = Codegen.get_ts_type(%{type: Ash.Type.Struct, constraints: constraints})

      assert result ==
               "{name: string, active: boolean | null, __type: \"TypedMap\", __primitiveFields: \"name\" | \"active\"}"
    end

    test "converts struct with instance_of to resource type" do
      constraints = [instance_of: Todo]
      result = Codegen.get_ts_type(%{type: Ash.Type.Struct, constraints: constraints})
      assert String.contains?(result, "TodoResourceSchema")
    end

    test "converts unconstrained struct to generic record" do
      result = Codegen.get_ts_type(%{type: Ash.Type.Struct, constraints: []})
      assert result == "Record<string, any>"
    end
  end

  describe "get_ts_type/2 - enum types" do
    test "converts Ash.Type.Enum to union type via behaviour check" do
      result = Codegen.get_ts_type(%{type: AshTypescript.Test.Todo.Status, constraints: []})
      assert result == "\"cancelled\" | \"finished\" | \"ongoing\" | \"pending\""
    end

    test "converts enum in array to array of union types" do
      result =
        Codegen.get_ts_type(%{type: {:array, AshTypescript.Test.Todo.Status}, constraints: []})

      assert result == "Array<\"cancelled\" | \"finished\" | \"ongoing\" | \"pending\">"
    end

    test "handles enum in map field constraints" do
      constraints = [
        fields: [
          status: [type: AshTypescript.Test.Todo.Status, allow_nil?: false]
        ]
      ]

      result = Codegen.get_ts_type(%{type: Ash.Type.Map, constraints: constraints})

      assert result ==
               "{status: \"cancelled\" | \"finished\" | \"ongoing\" | \"pending\", __type: \"TypedMap\", __primitiveFields: \"status\"}"
    end

    test "handles enum in union type" do
      constraints = [
        types: [
          status: [type: AshTypescript.Test.Todo.Status, constraints: []],
          string: [type: :string, constraints: []]
        ]
      ]

      result = Codegen.get_ts_type(%{type: Ash.Type.Union, constraints: constraints})
      assert String.contains?(result, "pending")
      assert String.contains?(result, "string")
    end

    test "handles enum in struct fields" do
      constraints = [
        fields: [
          status: [type: AshTypescript.Test.Todo.Status, allow_nil?: false],
          name: [type: :string, allow_nil?: false]
        ]
      ]

      result = Codegen.get_ts_type(%{type: Ash.Type.Struct, constraints: constraints})
      assert String.contains?(result, "pending")
      assert String.contains?(result, "name: string")
    end
  end

  describe "get_ts_type/2 - action metadata" do
    test "maps typed map metadata to its value type" do
      constraints = [
        fields: [
          id: [type: :uuid, allow_nil?: false],
          entries: [
            type: {:array, :map},
            allow_nil?: false,
            constraints: [items: [fields: [id: [type: :uuid, allow_nil?: false]]]]
          ]
        ]
      ]

      metadata = %Ash.Info.Manifest.Metadata{
        name: :change_summary,
        type: Ash.Info.Manifest.Generator.TypeResolver.resolve(Ash.Type.Map, constraints)
      }

      assert Codegen.get_ts_type(metadata) == "{id: UUID, entries: Array<{id: UUID}>}"
    end
  end

  describe "build_map_type/2" do
    test "builds map type with all fields" do
      fields = [
        %{
          name: :name,
          type: Ash.Info.Manifest.Generator.TypeResolver.resolve(Ash.Type.String, []),
          allow_nil?: false
        },
        %{
          name: :age,
          type: Ash.Info.Manifest.Generator.TypeResolver.resolve(Ash.Type.Integer, []),
          allow_nil?: true
        }
      ]

      result = Codegen.build_map_type(fields)

      assert result ==
               "{name: string, age: number | null, __type: \"TypedMap\", __primitiveFields: \"name\" | \"age\"}"
    end

    test "builds map type with selected fields only" do
      fields = [
        %{
          name: :name,
          type: Ash.Info.Manifest.Generator.TypeResolver.resolve(Ash.Type.String, []),
          allow_nil?: false
        },
        %{
          name: :age,
          type: Ash.Info.Manifest.Generator.TypeResolver.resolve(Ash.Type.Integer, []),
          allow_nil?: true
        },
        %{
          name: :email,
          type: Ash.Info.Manifest.Generator.TypeResolver.resolve(Ash.Type.String, []),
          allow_nil?: false
        }
      ]

      result = Codegen.build_map_type(fields, ["name", "age"])

      assert result ==
               "{name: string, age: number | null, __type: \"TypedMap\", __primitiveFields: \"name\" | \"age\"}"
    end

    test "handles empty field list" do
      result = Codegen.build_map_type([])
      assert result == "{, __type: \"TypedMap\", __primitiveFields: never}"
    end

    test "map field with no declared subfields is a selectable primitive" do
      fields = [
        %{
          name: :name,
          type: Ash.Info.Manifest.Generator.TypeResolver.resolve(Ash.Type.String, []),
          allow_nil?: false
        },
        %{
          name: :metadata,
          type: Ash.Info.Manifest.Generator.TypeResolver.resolve(Ash.Type.Map, []),
          allow_nil?: true
        }
      ]

      result = Codegen.build_map_type(fields)

      assert result ==
               "{name: string, metadata: Record<string, any> | null, __type: \"TypedMap\", __primitiveFields: \"name\" | \"metadata\"}"
    end

    test "typed map whose only field is a plain map does not collapse to never" do
      fields = [
        %{
          name: :metadata,
          type: Ash.Info.Manifest.Generator.TypeResolver.resolve(Ash.Type.Map, []),
          allow_nil?: false
        }
      ]

      result = Codegen.build_map_type(fields)

      assert result =~ "__primitiveFields: \"metadata\""
      refute result =~ "__primitiveFields: never"
    end

    test "array of plain maps is a selectable primitive" do
      fields = [
        %{
          name: :entries,
          type:
            Ash.Info.Manifest.Generator.TypeResolver.resolve(
              {:array, Ash.Type.Map},
              []
            ),
          allow_nil?: false
        }
      ]

      result = Codegen.build_map_type(fields)

      assert result =~ "__primitiveFields: \"entries\""
    end

    test "map field with declared subfields is still excluded from primitive fields" do
      fields = [
        %{
          name: :name,
          type: Ash.Info.Manifest.Generator.TypeResolver.resolve(Ash.Type.String, []),
          allow_nil?: false
        },
        %{
          name: :details,
          type:
            Ash.Info.Manifest.Generator.TypeResolver.resolve(
              Ash.Type.Map,
              fields: [count: [type: :integer, allow_nil?: false]]
            ),
          allow_nil?: false
        }
      ]

      result = Codegen.build_map_type(fields)

      # Nested typed maps need `{ details: [...] }` selection, so they must not
      # appear in the primitive union.
      assert result =~ "__primitiveFields: \"name\"}"
      refute result =~ "\"details\""
    end
  end

  describe "error handling" do
    test "raises error for unsupported type" do
      unsupported_type = MyApp.CustomUnsupportedType

      assert_raise RuntimeError, ~r/unsupported type/, fn ->
        Codegen.get_ts_type(%{type: unsupported_type, constraints: []})
      end
    end
  end

  describe "integration tests with real resources" do
    test "generates complete Todo resource schema" do
      result = Codegen.generate_unified_resource_schema(Todo, [Todo, TodoComment])

      assert result =~ "id: UUID;"
      assert result =~ "title: string;"
      assert result =~ "description: string | null;"
      assert result =~ "completed: boolean | null;"
      assert result =~ "status: \"cancelled\" | \"finished\" | \"ongoing\" | \"pending\" | null;"
      assert result =~ "priority: \"high\" | \"low\" | \"medium\" | \"urgent\" | null;"
      assert result =~ "dueDate: AshDate | null;"
      assert result =~ "tags: Array<string> | null;"
      assert result =~ "userId: UUID;"

      # Count aggregates are never nullable
      assert result =~ "commentCount: number;"
      refute result =~ "commentCount: number | null"

      # Calculations keep their declared type, nullable
      assert result =~ "isOverdue: boolean | null;"
      assert result =~ "daysUntilDue: number | null;"
    end

    test "generates embedded resource references in Todo resource schema" do
      # TodoMetadata must be in the allowed resource list for the embedded
      # attribute/array-of-embedded fields to be emitted at all.
      result = Codegen.generate_unified_resource_schema(Todo, [Todo, TodoComment, TodoMetadata])

      assert result =~
               "metadata: { __type: \"Relationship\"; __resource: TodoMetadataResourceSchema | null; };"

      assert result =~
               "metadataHistory: { __type: \"Relationship\"; __array: true; __resource: TodoMetadataResourceSchema | null; };"
    end

    test "generates complete TodoComment resource schema" do
      result = Codegen.generate_unified_resource_schema(TodoComment, [Todo, TodoComment])

      assert result =~ "id: UUID;"
      assert result =~ "content: string;"
      assert result =~ "authorName: string;"
      assert result =~ "rating: number | null;"
      assert result =~ "isHelpful: boolean | null;"
      assert result =~ "todoId: UUID;"
      assert result =~ "userId: UUID;"
    end
  end

  describe "untyped_map_type configuration" do
    test "uses default Record<string, any> when not configured" do
      # Default behavior
      result = Codegen.get_ts_type(%{type: Ash.Type.Map, constraints: []})
      assert result == "Record<string, any>"

      result = Codegen.get_ts_type(%{type: :map})
      assert result == "Record<string, any>"

      result = Codegen.get_ts_type(%{type: Ash.Type.Keyword, constraints: []})
      assert result == "Record<string, any>"

      result = Codegen.get_ts_type(%{type: Ash.Type.Tuple, constraints: []})
      assert result == "Record<string, any>"

      result = Codegen.get_ts_type(%{type: Ash.Type.Struct, constraints: []})
      assert result == "Record<string, any>"
    end

    test "uses configured type when untyped_map_type is set" do
      # Save original config
      original_config = Application.get_env(:ash_typescript, :untyped_map_type)

      try do
        # Set custom config
        Application.put_env(:ash_typescript, :untyped_map_type, "Record<string, unknown>")

        # Test that all untyped map types use the configured value
        result = Codegen.get_ts_type(%{type: Ash.Type.Map, constraints: []})
        assert result == "Record<string, unknown>"

        result = Codegen.get_ts_type(%{type: :map})
        assert result == "Record<string, unknown>"

        result = Codegen.get_ts_type(%{type: Ash.Type.Keyword, constraints: []})
        assert result == "Record<string, unknown>"

        result = Codegen.get_ts_type(%{type: Ash.Type.Tuple, constraints: []})
        assert result == "Record<string, unknown>"

        result = Codegen.get_ts_type(%{type: Ash.Type.Struct, constraints: []})
        assert result == "Record<string, unknown>"
      after
        # Restore original config
        if original_config do
          Application.put_env(:ash_typescript, :untyped_map_type, original_config)
        else
          Application.delete_env(:ash_typescript, :untyped_map_type)
        end
      end
    end

    test "uses custom type when untyped_map_type is set to custom value" do
      # Save original config
      original_config = Application.get_env(:ash_typescript, :untyped_map_type)

      try do
        # Set custom type
        Application.put_env(:ash_typescript, :untyped_map_type, "MyCustomMapType")

        result = Codegen.get_ts_type(%{type: Ash.Type.Map, constraints: []})
        assert result == "MyCustomMapType"

        result = Codegen.get_ts_type(%{type: Ash.Type.Keyword, constraints: []})
        assert result == "MyCustomMapType"
      after
        # Restore original config
        if original_config do
          Application.put_env(:ash_typescript, :untyped_map_type, original_config)
        else
          Application.delete_env(:ash_typescript, :untyped_map_type)
        end
      end
    end

    test "constrained maps still use typed objects regardless of config" do
      # Save original config
      original_config = Application.get_env(:ash_typescript, :untyped_map_type)

      try do
        # Set custom config
        Application.put_env(:ash_typescript, :untyped_map_type, "Record<string, unknown>")

        # Constrained maps should still generate typed objects
        constraints = [
          fields: [
            name: [type: :string, allow_nil?: false],
            age: [type: :integer, allow_nil?: true]
          ]
        ]

        result = Codegen.get_ts_type(%{type: Ash.Type.Map, constraints: constraints})

        # Should still generate a typed object, not use the untyped_map_type
        assert result ==
                 "{name: string, age: number | null, __type: \"TypedMap\", __primitiveFields: \"name\" | \"age\"}"
      after
        # Restore original config
        if original_config do
          Application.put_env(:ash_typescript, :untyped_map_type, original_config)
        else
          Application.delete_env(:ash_typescript, :untyped_map_type)
        end
      end
    end

    test "get_ts_input_type uses configured untyped_map_type" do
      # Save original config
      original_config = Application.get_env(:ash_typescript, :untyped_map_type)

      try do
        # Set custom config
        Application.put_env(:ash_typescript, :untyped_map_type, "Record<string, unknown>")

        # Test input type generation
        result = Codegen.get_ts_input_type(%{type: Ash.Type.Map, constraints: []})
        assert result == "Record<string, unknown>"
      after
        # Restore original config
        if original_config do
          Application.put_env(:ash_typescript, :untyped_map_type, original_config)
        else
          Application.delete_env(:ash_typescript, :untyped_map_type)
        end
      end
    end
  end
end
