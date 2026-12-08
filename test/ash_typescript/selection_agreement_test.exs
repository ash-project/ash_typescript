# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.SelectionAgreementTest do
  # The harness of `mix test.agreement` (`AshTypescript.Test.SelectionAgreement`):
  # how it reads the types' verdicts from `tsc`, how it judges disagreements
  # against its rules, the runtime's verdicts it records, and the breadth of
  # the probes it generates. The agreement itself is checked by
  # `mix test.agreement`, which needs the generated TypeScript.
  use ExUnit.Case, async: true

  alias AshTypescript.Test.SelectionAgreement

  @moduletag :ash_typescript

  defp probe(id, runtime, types, extra \\ %{}) do
    Map.merge(
      %{
        id: id,
        action: "list_todos",
        fields_type: "ListTodosFields",
        selection: ["id"],
        positions: [{:read, :resource}, {:attribute, :leaf}],
        restrictions: :none,
        verdict: runtime,
        error: if(runtime == :rejected, do: :unknown_field),
        reason: if(runtime == :rejected, do: {:unknown_field, :id, []}),
        types: types
      },
      extra
    )
  end

  defp rule(name, kind, match),
    do: %{name: name, kind: kind, fix: if(kind == :bug, do: :types), reason: "r", match: match}

  describe "evaluate/2" do
    test "cases both sides agree on are not reported" do
      cases = [probe("c1", :accepted, :accepted), probe("c2", :rejected, :rejected)]

      assert %{unexplained: [], stale: [], misdirected: [], overlapping: [], explained: %{}} =
               SelectionAgreement.evaluate(cases, [])
    end

    test "a disagreement no rule explains is reported, in both directions" do
      looser = probe("c1", :rejected, :accepted)
      stricter = probe("c2", :accepted, :rejected)

      assert %{unexplained: [^looser, ^stricter]} =
               SelectionAgreement.evaluate([looser, stricter], [])
    end

    test "a rule explains the disagreements it matches, and only those" do
      matched = probe("c1", :rejected, :accepted, %{error: :requires_field_selection})
      agreeing = probe("c2", :rejected, :rejected, %{error: :requires_field_selection})
      rules = [rule(:empty, :bug, &(&1.error == :requires_field_selection))]

      assert %{unexplained: [], stale: [], explained: %{empty: [^matched]}} =
               SelectionAgreement.evaluate([matched, agreeing], rules)
    end

    test "a rule that explains no disagreement is stale" do
      agreeing = probe("c1", :rejected, :rejected)
      rules = [rule(:fixed, :bug, fn _ -> true end)]

      assert %{stale: [:fixed]} = SelectionAgreement.evaluate([agreeing], rules)
    end

    test "an intended difference may only have the types reject what the runtime accepts" do
      stricter = probe("c1", :accepted, :rejected)
      looser = probe("c2", :rejected, :accepted)
      rules = [rule(:strict, :intended, fn _ -> true end)]

      assert %{misdirected: [{:strict, ^looser}], explained: %{strict: [^stricter, ^looser]}} =
               SelectionAgreement.evaluate([stricter, looser], rules)
    end

    test "a stated exception may have the types accept what the runtime rejects" do
      looser = probe("c1", :rejected, :accepted)
      rules = [rule(:stated, :exception, fn _ -> true end)]

      assert %{misdirected: [], unexplained: [], explained: %{stated: [^looser]}} =
               SelectionAgreement.evaluate([looser], rules)
    end

    test "a disagreement two rules explain is reported" do
      disagreement = probe("c1", :rejected, :accepted)
      rules = [rule(:a, :bug, fn _ -> true end), rule(:b, :bug, fn _ -> true end)]

      assert %{overlapping: [{^disagreement, [:a, :b]}]} =
               SelectionAgreement.evaluate([disagreement], rules)
    end
  end

  describe "types_rejected/2" do
    @source """
    import type { ListTodosFields } from "../generated";

    export const c00001 = ["id"] satisfies ListTodosFields;
    export const c00002 = ["nope"] satisfies ListTodosFields;
    """

    test "maps each error line to the probe on it" do
      output = """
      agreement/probes.ts(4,23): error TS2322: Type '"nope"' is not assignable to type 'X'.
        Detail lines are ignored.
      """

      assert SelectionAgreement.types_rejected(output, @source) == MapSet.new(["c00002"])
    end

    test "an error on a line that holds no probe raises" do
      output = "agreement/probes.ts(1,15): error TS2305: Module has no exported member 'X'.\n"

      assert_raise ArgumentError,
                   "tsc reported an error outside the probes: agreement/probes.ts(1,15): " <>
                     "error TS2305: Module has no exported member 'X'.",
                   fn -> SelectionAgreement.types_rejected(output, @source) end
    end
  end

  describe "classify/1" do
    test "records the runtime's verdict and error" do
      [accepted, rejected] =
        SelectionAgreement.classify([
          %{action: "list_todos", selection: ["id"]},
          %{action: "list_todos", selection: ["zzNotAField"]}
        ])

      assert %{verdict: :accepted, error: nil, reason: nil} = accepted
      assert %{verdict: :rejected, error: :unknown_field} = rejected
      assert {:unknown_field, "zzNotAField", _resource, _path} = rejected.reason
    end
  end

  describe "the rules" do
    test "bugs name where their fix belongs, intended differences and exceptions don't" do
      for rule <- SelectionAgreement.known_bugs() do
        assert rule.kind == :bug and rule.fix in [:types, :ash_rpc], inspect(rule.name)
      end

      for rule <- SelectionAgreement.intended_differences() do
        assert rule.kind == :intended and is_nil(rule.fix), inspect(rule.name)
      end

      for rule <- SelectionAgreement.stated_exceptions() do
        assert rule.kind == :exception and is_nil(rule.fix), inspect(rule.name)
      end
    end
  end

  # Every kind of position the selection space has in the test domain, so a
  # fixture change can't silently stop probing one.
  @positions [
    {:read, :resource},
    {:create, :resource},
    {:update, :resource},
    {:generic_return, :typed_map},
    {:generic_return, :resource},
    {:attribute, :embedded_resource},
    {:attribute, :typed_map},
    {:attribute, :typed_struct},
    {:attribute, :typed_keyword},
    {:attribute, :typed_tuple},
    {:attribute, :union},
    {:calculation, :resource},
    {:calculation, :typed_map},
    {:calculation, :typed_struct},
    {:calculation, :union},
    {:aggregate, :embedded_resource},
    {:aggregate, :union},
    {:relationship, :resource},
    {:typed_field, :embedded_resource},
    {:typed_field, :typed_map},
    {:typed_field, :resource},
    {:union_member, :embedded_resource},
    {:union_member, :typed_map},
    {:union_member, :resource},
    {:union_member, :leaf},
    {:empty, :leaf},
    {:empty, :root},
    {:unknown, :leaf},
    {:nested_scalar, :leaf}
  ]

  test "generic actions returning different anonymous typed maps are sampled separately" do
    actions = MapSet.new(SelectionAgreement.cases(), & &1.action)

    assert MapSet.subset?(MapSet.new(["get_metadata_report", "get_nested_stats"]), actions)
  end

  test "a typed map nested in another anonymous typed map is probed inside" do
    assert Enum.any?(
             SelectionAgreement.cases(),
             &match?(
               [%{"metadata" => [%{"advancedSettings" => [%{"display" => [_ | _]}]}]}],
               &1.selection
             )
           )
  end

  test "the probes reach every kind of position" do
    reached =
      SelectionAgreement.cases()
      |> Enum.flat_map(& &1.positions)
      |> MapSet.new()

    assert @positions -- MapSet.to_list(reached) == []
  end
end
