# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Rpc.CompositePrimaryKeyTest do
  @moduledoc """
  Tests for composite primary key identity types in TypeScript codegen.
  """
  use ExUnit.Case, async: false

  # Snapshot the global config this module mutates so it cannot leak into
  # later test modules, and generate once with namespace files off.
  setup_all do
    AshTypescript.Test.TestHelpers.restore_application_env_on_exit([:enable_namespace_files])
    Application.put_env(:ash_typescript, :enable_namespace_files, false)

    {:ok, generated_content} =
      AshTypescript.Test.CodegenTestHelper.generate_all_content()

    {:ok, generated: generated_content}
  end

  describe "composite primary key TypeScript generation" do
    test "generates object type for composite primary key in update function", %{
      generated: generated
    } do
      assert generated =~
               ~r/export async function updateTenantSetting.*\n\s+config: \{\n\s*tenant\?: string;\n\s*identity: \{ tenantId: UUID; settingKey: string \}/s
    end

    test "generates union types for composite primary key in validation function", %{
      generated: generated
    } do
      assert generated =~
               ~r/export async function validateUpdateTenantSetting.*\n\s+config: \{\n\s*tenant\?: string;\n\s*identity: \{ tenantId: UUID \| string; settingKey: string \}/s
    end

    test "generates object type for composite primary key in destroy function", %{
      generated: generated
    } do
      assert generated =~
               ~r/export async function destroyTenantSetting.*\n\s+config: \{\n\s*tenant\?: string;\n\s*identity: \{ tenantId: UUID; settingKey: string \}/s
    end

    test "generates union types for composite primary key in destroy validation function", %{
      generated: generated
    } do
      assert generated =~
               ~r/export async function validateDestroyTenantSetting.*\n\s+config: \{\n\s*tenant\?: string;\n\s*identity: \{ tenantId: UUID \| string; settingKey: string \}/s
    end

    test "generates object type for composite primary key in channel function", %{
      generated: generated
    } do
      assert generated =~
               ~r/export async function updateTenantSettingChannel.*config: \{\n\s+channel: Channel;\n\s+tenant\?: string;\n\s+identity: \{ tenantId: UUID; settingKey: string \}/s
    end
  end
end
