# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.StringTypeValuesTest do
  @moduledoc """
  The fixture table `test/ts/fixtures/stringTypeValues.json` holds, per
  argument of `AshTypescript.Test.TemporalValues.accept`, strings Ash casts
  (`accept`) and strings it doesn't (`reject`). `testZod` / `testValibot`
  check the generated schemas against the same table, so together they hold
  the rule: a schema accepts a string iff Ash casts it.

  The first values that matter are the server's own: a value fetched from the
  server and sent back must pass the schema. Each type's serialized samples
  (what ash_rpc sends, `to_iso8601/1`) must be in `accept` and cast back to
  the value.
  """
  use ExUnit.Case, async: true

  @table "test/ts/fixtures/stringTypeValues.json"
         |> File.read!()
         |> Jason.decode!()
         |> Map.delete("_comment")

  @types %{
    "datetime" => :datetime,
    "utc_datetime" => :utc_datetime,
    "utc_datetime_usec" => :utc_datetime_usec,
    "naive_datetime" => :naive_datetime,
    "time" => :time,
    "time_usec" => :time_usec,
    "duration" => :duration,
    "uuid" => :uuid,
    "uuid_v7" => :uuid_v7
  }

  # Values as the server holds them, per table type.
  defp server_values("datetime"), do: [~U[2024-01-01 10:00:00Z]]

  defp server_values("utc_datetime"), do: [~U[2024-01-01 10:00:00Z]]
  defp server_values("utc_datetime_usec"), do: [~U[2024-01-01 10:00:00.123456Z]]

  defp server_values("naive_datetime"), do: [~N[2024-01-01 10:00:00]]

  defp server_values("time"), do: [~T[10:00:00]]
  defp server_values("time_usec"), do: [~T[10:00:00.123456]]

  defp server_values("duration"),
    do: [
      Duration.new!(day: 1),
      Duration.new!(hour: 1, minute: 30, second: 5, microsecond: {500_000, 6}),
      Duration.new!(day: -1),
      Duration.new!(year: 1, month: 2, week: 3, day: 4)
    ]

  defp server_values("uuid"), do: ["f47ac10b-58cc-4372-a567-0e02b2c3d479"]
  defp server_values("uuid_v7"), do: ["019389c5-3f2a-7c3e-9d4b-1a2b3c4d5e6f"]

  defp serialize(%module{} = value) when module in [DateTime, NaiveDateTime, Time, Duration],
    do: module.to_iso8601(value)

  defp serialize(value) when is_binary(value), do: value

  # A string Ash casts to a value; `""` casts to `nil`, which is no value.
  defp cast(type, value) do
    {:ok, constraints} = Ash.Type.init(type, [])

    with {:ok, cast} when not is_nil(cast) <- Ash.Type.cast_input(type, value, constraints),
         {:ok, cast} <- Ash.Type.apply_constraints(type, cast, constraints) do
      {:ok, cast}
    else
      _ -> :error
    end
  end

  test "every argument of the fixture action has an entry" do
    arguments =
      AshTypescript.Test.TemporalValues
      |> Ash.Resource.Info.action(:accept)
      |> Map.fetch!(:arguments)
      |> Enum.map(&AshTypescript.FieldFormatter.format_field_name(&1.name, :camel_case))
      |> Enum.sort()

    assert Enum.sort(Map.keys(@table)) == arguments
  end

  test "Ash casts every accepted string and no rejected one" do
    wrong =
      for {field, %{"type" => type, "accept" => accept, "reject" => reject}} <- @table,
          {value, expected} <- Enum.map(accept, &{&1, true}) ++ Enum.map(reject, &{&1, false}),
          match?({:ok, _}, cast(Map.fetch!(@types, type), value)) != expected do
        "#{field} (#{type}) #{inspect(value)}: listed under " <>
          "#{if expected, do: "accept", else: "reject"}, but Ash " <>
          "#{if expected, do: "rejects", else: "casts"} it"
      end

    assert wrong == []
  end

  test "the server's serialized values are accepted and cast back to the value" do
    wrong =
      for {field, %{"type" => type, "accept" => accept}} <- @table,
          value <- server_values(type),
          string = serialize(value),
          problem = round_trip_problem(Map.fetch!(@types, type), value, string, accept),
          do: "#{field} (#{type}) #{inspect(string)}: #{problem}"

    assert wrong == []
  end

  defp round_trip_problem(type, value, string, accept) do
    cond do
      string not in accept -> "not in the table's accept list"
      cast(type, string) != {:ok, value} -> "casts to #{inspect(cast(type, string))}"
      true -> nil
    end
  end
end
