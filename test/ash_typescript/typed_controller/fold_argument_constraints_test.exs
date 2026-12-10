# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.TypedController.FoldArgumentConstraintsTest do
  @moduledoc """
  Pins the compile-time half of the typed-controller argument semantics:
  the `FoldArgumentConstraints` transformer validates route-argument
  constraints against `Ash.Type.constraints/1` (invalid constraints are
  compile errors, exactly as in Ash) and folds type defaults so downstream
  consumers (request handler, route Zod schemas) see explicit values.
  """

  use ExUnit.Case, async: true

  test "invalid argument constraints raise a DslError at compile time" do
    error =
      assert_raise Spark.Error.DslError, fn ->
        defmodule ControllerWithInvalidConstraints do
          use AshTypescript.TypedController

          typed_controller do
            module_name AshTypescript.Test.InvalidConstraintsController

            route :login do
              method(:post)
              run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "OK") end
              argument :code, :string, constraints: [bogus: true]
            end
          end
        end
      end

    assert error.message =~ "Invalid constraints for argument `code`"
    assert error.message =~ ":string"
  end

  test "valid constraints are folded with type defaults made explicit" do
    defmodule ControllerWithFoldedConstraints do
      use AshTypescript.TypedController

      typed_controller do
        module_name AshTypescript.Test.FoldedConstraintsController

        route :rename do
          method(:post)
          run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "OK") end
          argument :name, :string, constraints: [min_length: 3]
        end
      end
    end

    [route] =
      Spark.Dsl.Extension.get_entities(ControllerWithFoldedConstraints, [:typed_controller])

    [argument] = route.arguments

    # The declared constraint survives folding...
    assert argument.constraints[:min_length] == 3
    # ...and the string type's defaults become explicit, which is what drives
    # runtime trimming/""->nil and the derived min(1) in route Zod schemas.
    assert argument.constraints[:allow_empty?] == false
    assert argument.constraints[:trim?] == true
  end

  test "array arguments fold item constraints and survive runtime casting" do
    route =
      AshTypescript.Test.Session
      |> Spark.Dsl.Extension.get_entities([:typed_controller])
      |> Enum.find(&(&1.name == :search))

    tags = Enum.find(route.arguments, &(&1.name == :tags))

    assert tags.type == {:array, :string}

    # The outer array constraints gain their defaults, and the declared item
    # constraints are folded with the string defaults made explicit
    assert Keyword.get(tags.constraints, :nil_items?) == false
    items = Keyword.fetch!(tags.constraints, :items)
    assert Keyword.get(items, :min_length) == 2
    assert Keyword.get(items, :allow_empty?) == false
    assert Keyword.get(items, :trim?) == true

    type = Ash.Type.get_type(tags.type)

    assert {:ok, cast} = Ash.Type.cast_input(type, ["elixir", " ash "], tags.constraints)

    # Trimming is an item constraint, so it lands in apply_constraints
    assert {:ok, ["elixir", "ash"]} = Ash.Type.apply_constraints(type, cast, tags.constraints)

    # Item constraints are enforced, not decorative
    assert {:error, _} =
             Ash.Type.apply_constraints(type, ["a"], tags.constraints)
  end

  test "invalid returns constraints raise a DslError at compile time" do
    error =
      assert_raise Spark.Error.DslError, fn ->
        defmodule ControllerWithInvalidReturnConstraints do
          use AshTypescript.TypedController

          typed_controller do
            module_name AshTypescript.Test.InvalidReturnConstraintsController

            post :login do
              run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "OK") end
              returns :map
              constraints bogus: true
            end
          end
        end
      end

    assert error.message =~ "Invalid constraints for `returns` of route `login`"
    assert error.message =~ ":map"
  end

  test "a returns type that is not an Ash type raises a DslError at compile time" do
    error =
      assert_raise Spark.Error.DslError, fn ->
        defmodule ControllerWithInvalidReturnType do
          use AshTypescript.TypedController

          typed_controller do
            module_name AshTypescript.Test.InvalidReturnTypeController

            post :login do
              run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "OK") end
              returns {:array, :not_a_real_type}
            end
          end
        end
      end

    assert error.message =~ "Invalid `returns` type for route `login`"
    assert error.message =~ ":not_a_real_type"
  end

  test "an argument type that is not an Ash type raises a DslError at compile time" do
    error =
      assert_raise Spark.Error.DslError, fn ->
        defmodule ControllerWithInvalidArgumentType do
          use AshTypescript.TypedController

          typed_controller do
            module_name AshTypescript.Test.InvalidArgumentTypeController

            post :login do
              run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "OK") end
              argument :code, :not_a_real_type
            end
          end
        end
      end

    assert error.message =~ "Invalid type for argument `code`"
  end

  # The `returns` plain-data rule is checked when the manifest compiles:
  # test/ash_typescript/manifest/plain_data_test.exs.

  test "returns constraints are folded, including nested field constraints" do
    route =
      AshTypescript.Test.Session
      |> Spark.Dsl.Extension.get_entities([:typed_controller])
      |> Enum.find(&(&1.name == :search))

    assert route.returns == {:array, :map}
    assert Keyword.get(route.constraints, :nil_items?) == false

    fields = route.constraints |> Keyword.fetch!(:items) |> Keyword.fetch!(:fields)
    # `Ash.Type.init/2` resolves nested field types, as it does for Ash actions
    assert Keyword.fetch!(fields, :id)[:type] == Ash.Type.UUID
  end

  test "NewType argument constraints are initialized with the type's own constraints" do
    route =
      AshTypescript.Test.Session
      |> Spark.Dsl.Extension.get_entities([:typed_controller])
      |> Enum.find(&(&1.name == :update_provider))

    # Without `Ash.Type.init/2` a NewType's `fields` never reach casting, so
    # nested values (e.g. atom enums) would be passed through uncast
    assert route.returns == AshTypescript.Test.CustomMetadata
    assert route.constraints |> Keyword.fetch!(:fields) |> Keyword.has_key?(:is_active?)
  end

  test "routes without returns keep empty constraints" do
    route =
      AshTypescript.Test.Session
      |> Spark.Dsl.Extension.get_entities([:typed_controller])
      |> Enum.find(&(&1.name == :logout))

    assert route.returns == nil
    assert route.constraints == []
  end

  describe "literal defaults" do
    test "are cast and constrained at compile time" do
      defmodule ControllerWithLiteralDefaults do
        use AshTypescript.TypedController

        typed_controller do
          module_name AshTypescript.Test.LiteralDefaultsController

          get :page do
            run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "OK") end
            argument :size, :integer, default: "25"
            argument :label, :string, default: "  none  "
            argument :fun, :integer, default: &System.os_time/0
          end
        end
      end

      [route] =
        Spark.Dsl.Extension.get_entities(ControllerWithLiteralDefaults, [:typed_controller])

      defaults = Map.new(route.arguments, &{&1.name, &1.default})

      assert defaults.size == 25
      assert defaults.label == "none"
      assert is_function(defaults.fun)
    end

    test "that don't cast are a compile error" do
      error =
        assert_raise Spark.Error.DslError, fn ->
          defmodule ControllerWithUncastableDefault do
            use AshTypescript.TypedController

            typed_controller do
              module_name AshTypescript.Test.UncastableDefaultController

              get :page do
                run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "OK") end
                argument :size, :integer, default: "many"
              end
            end
          end
        end

      assert error.path == [:typed_controller, :page, :argument, :size]

      assert error.message =~
               "The default \"many\" of argument `size` is not a valid :integer: is invalid"
    end

    test "that fail the constraints are a compile error" do
      error =
        assert_raise Spark.Error.DslError, fn ->
          defmodule ControllerWithConstraintFailingDefault do
            use AshTypescript.TypedController

            typed_controller do
              module_name AshTypescript.Test.ConstraintFailingDefaultController

              get :page do
                run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "OK") end
                argument :size, :integer, default: 50, constraints: [max: 10]
              end
            end
          end
        end

      assert error.message =~
               "The default 50 of argument `size` is not a valid :integer: must be less than or equal to 10"
    end

    # Ash casts "" to nil (`allow_empty?: false`), and a nil default is no
    # default: the argument would silently become required.
    test "that cast to nil on a non-nilable argument are a compile error" do
      error =
        assert_raise Spark.Error.DslError, fn ->
          defmodule ControllerWithNilCastDefault do
            use AshTypescript.TypedController

            typed_controller do
              module_name AshTypescript.Test.NilCastDefaultController

              get :search do
                run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "OK") end
                argument :q, :string, allow_nil?: false, default: ""
              end
            end
          end
        end

      assert error.path == [:typed_controller, :search, :argument, :q]

      assert error.message =~
               "The default \"\" of argument `q` is not a valid :string: it casts to nil, " <>
                 "and the argument isn't allow_nil?"
    end

    test "that cast to nil on a nilable argument compile" do
      defmodule ControllerWithNilableNilCastDefault do
        use AshTypescript.TypedController

        typed_controller do
          module_name AshTypescript.Test.NilableNilCastDefaultController

          get :search do
            run fn conn, _params -> Plug.Conn.send_resp(conn, 200, "OK") end
            argument :q, :string, default: ""
          end
        end
      end

      assert [%{arguments: [%{name: :q, default: nil}]}] =
               Spark.Dsl.Extension.get_entities(ControllerWithNilableNilCastDefault, [
                 :typed_controller
               ])
    end
  end
end
