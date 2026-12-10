# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Resource.VerifyArgumentNamesTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureIO

  alias AshTypescript.VerifierChecker

  test "an entry for a declared argument passes, also one named like a field" do
    defmodule ArgumentsRes do
      use Ash.Resource,
        domain: nil,
        data_layer: Ash.DataLayer.Ets,
        extensions: [AshTypescript.Resource]

      typescript do
        type_name "VerifyArgumentNamesArgumentsRes"
        argument_names search: [query_1: "queryOne", is_done?: "onlyDone"]
      end

      attributes do
        uuid_primary_key :id
        attribute :is_done?, :boolean, public?: true
      end

      actions do
        read :search do
          argument :query_1, :string
          argument :is_done?, :boolean
        end
      end
    end

    assert :ok = VerifierChecker.check_all_verifiers([ArgumentsRes])
  end

  test "an accepted attribute, an unknown input and an unknown action are rejected" do
    capture_io(:stderr, fn ->
      defmodule BadRes do
        use Ash.Resource,
          domain: nil,
          data_layer: Ash.DataLayer.Ets,
          extensions: [AshTypescript.Resource]

        typescript do
          type_name "VerifyArgumentNamesBadRes"

          argument_names create: [title_1: "heading"],
                         search: [nope: "nope", query: "q"],
                         missing: [x: "x"]
        end

        attributes do
          uuid_primary_key :id
          attribute :title_1, :string, public?: true
        end

        actions do
          create :create, accept: [:title_1]

          read :search do
            argument :query, :string
          end
        end
      end
    end)

    assert {:error, message} = VerifierChecker.check_all_verifiers([__MODULE__.BadRes])

    resource = inspect(__MODULE__.BadRes)

    assert message ==
             String.trim_trailing("""
             Module: #{resource}
             Verifier: AshTypescript.Resource.Verifiers.VerifyArgumentNames
             Error: Invalid argument_names configuration found:

             - :title_1 of action :create on #{resource} is an attribute the action accepts, not an argument: give it its client name with field_names
             - :nope of action :search on #{resource} is not an argument of the action
             - Action :missing does not exist on #{resource}
             """)
  end
end
