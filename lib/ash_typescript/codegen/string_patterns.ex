# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Codegen.StringPatterns do
  @moduledoc false
  # JavaScript regex literals for the date/time and duration types, emitted the
  # same way by the zod and valibot generators in place of the libraries'
  # built-ins, which disagree with what Ash casts (zod's `z.iso.datetime()`
  # rejects naive values and offsets, valibot's `isoDateTime()` rejects seconds,
  # `z.iso.duration()` rejects signs and weeks, …).
  #
  # The rule: a schema accepts a string iff Ash casts it. The patterns are kept
  # true by test/ts/fixtures/stringTypeValues.json, checked against
  # `Ash.Type.cast_input/3` by test/ash_typescript/rpc/string_type_values_test.exs
  # and against the generated schemas by testZod / testValibot. They check a
  # value's shape, not the calendar: `2024-02-30` passes and fails on the server.

  @date ~S"\d{4}-(?:0[1-9]|1[0-2])-(?:0[1-9]|[12]\d|3[01])"
  @hour_minute ~S"(?:[01]\d|2[0-3]):[0-5]\d"
  @seconds ~S":[0-5]\d(?:[.,]\d+)?"
  @offset ~S"(?:Z|[+-](?:[01]\d|2[0-3]):?[0-5]\d)"

  # :datetime, :utc_datetime(_usec): a date alone, or a date and a time; an
  # offset only after seconds (Ash rejects `T10:00Z`).
  @datetime "/^#{@date}(?:[T ]#{@hour_minute}(?:#{@seconds}#{@offset}?)?)?$/"

  # :naive_datetime: a time is required; an offset after seconds is accepted
  # and dropped.
  @naive_datetime "/^#{@date}[T ]#{@hour_minute}(?:#{@seconds}#{@offset}?)?$/"

  # :time, :time_usec: seconds and a fraction are optional; an offset after
  # seconds is accepted and dropped.
  @time "/^#{@hour_minute}(?:#{@seconds}#{@offset}?)?$/"

  # :duration, as `Duration.from_iso8601/1` reads it: an optional sign, then
  # signed units in order, at least one; a fraction only on seconds.
  @duration "/^[+-]?P(?=[+-]?\\d|T[+-]?\\d)(?:[+-]?\\d+Y)?(?:[+-]?\\d+M)?(?:[+-]?\\d+W)?" <>
              "(?:[+-]?\\d+D)?(?:T(?=[+-]?\\d)(?:[+-]?\\d+H)?(?:[+-]?\\d+M)?" <>
              "(?:[+-]?\\d+(?:[.,]\\d+)?S)?)?$/"

  @patterns %{
    Ash.Type.DateTime => @datetime,
    Ash.Type.UtcDatetime => @datetime,
    Ash.Type.UtcDatetimeUsec => @datetime,
    Ash.Type.NaiveDatetime => @naive_datetime,
    Ash.Type.Time => @time,
    Ash.Type.TimeUsec => @time,
    Ash.Type.Duration => @duration
  }

  @doc "The JavaScript regex literal for `type`'s string values."
  @spec pattern!(module()) :: String.t()
  def pattern!(type), do: Map.fetch!(@patterns, type)

  @doc "Every type with a pattern."
  @spec types() :: [module()]
  def types, do: Map.keys(@patterns)
end
