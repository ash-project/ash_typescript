# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Codegen.ManifestDomainsTest.Author do
  @moduledoc false
  use Ash.Resource,
    domain: AshTypescript.Codegen.ManifestDomainsTest.Domain,
    data_layer: Ash.DataLayer.Ets,
    extensions: [AshTypescript.Resource]

  typescript do
    type_name "MdAuthor"
  end

  attributes do
    uuid_primary_key :id
    attribute :name, :string, public?: true
  end

  actions do
    defaults [:read]
  end
end

defmodule AshTypescript.Codegen.ManifestDomainsTest.Domain do
  @moduledoc false
  use Ash.Domain,
    otp_app: :ash_typescript,
    extensions: [AshTypescript.Rpc],
    validate_config_inclusion?: false

  typescript_rpc do
    resource AshTypescript.Codegen.ManifestDomainsTest.Author do
      rpc_action :list_md_authors, :read
    end
  end

  resources do
    resource AshTypescript.Codegen.ManifestDomainsTest.Author
  end
end

defmodule AshTypescript.Codegen.ManifestDomainsTest do
  @moduledoc """
  Codegen generates the domains of the manifest it is given, never the
  otp_app's `:ash_domains`. A manifest built with `domains:` (the way to merge
  the domains of several apps into one manifest) gets its resource schemas and
  filter types whatever the app's own domains are.
  """
  use ExUnit.Case, async: false

  alias AshTypescript.Codegen.ManifestDomainsTest.Domain
  alias AshTypescript.Test.{CodegenTestHelper, InlineManifest}

  setup_all do
    %{manifest: InlineManifest.build!(domains: [Domain])}
  end

  test "codegen generates the manifest's domains for an app without them", %{manifest: manifest} do
    assert {:ok, content} =
             CodegenTestHelper.generate_all_content(:manifest_domains_unconfigured_app,
               manifest: manifest
             )

    assert content =~ "export async function listMdAuthors"
    assert content =~ "export type MdAuthorResourceSchema"
    assert content =~ "export type MdAuthorFilterInput"
  end

  test "codegen for a scoped manifest ignores the otp_app's other domains", %{
    manifest: manifest
  } do
    assert {:ok, content} =
             CodegenTestHelper.generate_all_content(:ash_typescript, manifest: manifest)

    assert content =~ "export type MdAuthorResourceSchema"
    refute content =~ "export type TodoResourceSchema"
  end

  test "the manifest records the domains it was built from", %{manifest: manifest} do
    assert AshTypescript.Manifest.Custom.domains(manifest) == [Domain]
  end
end
