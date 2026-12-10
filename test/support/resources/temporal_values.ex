# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Test.TemporalValues do
  @moduledoc """
  One argument per date/time, duration and UUID type, so the generated
  `acceptTemporalValuesZodSchema` / `ValibotSchema` hold a schema for each.
  The shared fixture table `test/ts/fixtures/stringTypeValues.json` is checked
  against these schemas by `testZod` / `testValibot`, and against
  `Ash.Type.cast_input/3` by `test/ash_typescript/rpc/string_type_values_test.exs`.
  """
  use Ash.Resource,
    domain: AshTypescript.Test.Domain,
    extensions: [AshTypescript.Resource]

  typescript do
    type_name "TemporalValues"
  end

  actions do
    action :accept, :boolean do
      argument :at_datetime, :datetime
      argument :at_naive, :naive_datetime
      argument :at_utc, :utc_datetime
      argument :at_utc_usec, :utc_datetime_usec
      argument :at_time, :time
      argument :at_time_usec, :time_usec
      argument :span, :duration
      argument :ref, :uuid
      argument :ref_v7, :uuid_v7

      run fn _input, _context -> {:ok, true} end
    end
  end
end
