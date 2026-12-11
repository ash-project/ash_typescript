# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.Manifest.Verifiers.VerifyCustomTypeFields do
  @moduledoc """
  Compile-time check of the declared fields of map-like custom types (see
  `AshTypescript.TypeSystem.CustomTypeFields`), which make a type selectable
  by sub-field.

  Fails, in one aggregated error, on:

    * a malformed `config :ash_typescript, custom_type_fields` entry, or an
      entry for a module that is neither map-like nor Money, or a NewType
      over a type the manifest classifies (a typed map, a struct, …),
      whether the manifest reaches the module or not;
    * a malformed `typescript_fields/0` result of a map-like type the manifest
      reaches (and no config entry overrides), or of the subtype a reached
      NewType inherits it from;
    * a declared field whose type isn't an Ash type, or isn't scalar
      (`CustomTypeFields.scalar?/1`);
    * a sub-field client name, explicit or made by the output formatter, that
      isn't a TypeScript identifier or that two fields share.

  The shape rules are `CustomTypeFields.spec_problems/1`, so whatever passes
  here declares fields. Built-in Money and `composite_types/1` aren't checked
  for errors: they declared nothing in 0.19.3, so an app that compiled then
  keeps compiling. A reached composite type with a non-scalar field declares
  nothing and stays selectable bare only; it gets a warning instead.
  """

  use Spark.Dsl.Verifier

  alias AshTypescript.Manifest.Verifiers.VerifyMappableTypes
  alias AshTypescript.NameValidation
  alias AshTypescript.TypeSystem.CustomTypeFields
  alias Spark.Dsl.Verifier

  @config "config :ash_typescript, custom_type_fields"
  @entry_shape "{Module, [field: [type: …]]}"

  @impl true
  def verify(dsl) do
    do_verify(Verifier.get_persisted(dsl, :manifest), Verifier.get_persisted(dsl, :module))
  end

  defp do_verify(nil, _module), do: :ok

  defp do_verify(%Ash.Info.Manifest{} = manifest, module) do
    reached = reached_modules(manifest)

    warn_composite_types(reached)

    case config_offenders(AshTypescript.custom_type_fields()) ++
           typescript_fields_offenders(reached) do
      [] -> :ok
      offenders -> {:error, build_error(offenders, module)}
    end
  end

  # The modules of the reached `kind: :unknown` types, each once, in order.
  defp reached_modules(manifest) do
    manifest
    |> VerifyMappableTypes.unknown_types()
    |> Enum.map(fn {type, _context} -> type.module end)
    |> Enum.uniq()
  end

  # ─────────────────────────────────────────────────────────────────
  # custom_type_fields entries
  # ─────────────────────────────────────────────────────────────────

  defp config_offenders(entries) when is_list(entries) do
    {offenders, _seen} =
      Enum.flat_map_reduce(entries, MapSet.new(), fn
        {module, specs}, seen when is_atom(module) ->
          if MapSet.member?(seen, module),
            do: {[{module, "#{@config}: the type has more than one entry"}], seen},
            else: {config_entry_offenders(module, specs), MapSet.put(seen, module)}

        entry, seen ->
          line = "custom_type_fields entries must be #{@entry_shape}, got: #{inspect(entry)}"
          {[{@config, line}], seen}
      end)

    offenders
  end

  defp config_offenders(entries) do
    [
      {@config,
       "custom_type_fields must be a list of #{@entry_shape} entries, got: #{inspect(entries)}"}
    ]
  end

  defp config_entry_offenders(module, specs) do
    target =
      cond do
        CustomTypeFields.config_target?(module) ->
          []

        new_type?(module) and CustomTypeFields.map_like?(module) ->
          [
            "#{@config}: the type is a NewType over " <>
              "#{inspect(Ash.Type.NewType.subtype_of(module))}, not over a map-like " <>
              "custom type: a custom_type_fields entry only applies to map-like custom " <>
              "types and NewTypes over them"
          ]

        true ->
          [
            "#{@config}: the type is not a map-like custom type " <>
              "(storage_type :map, or composite?/1): " <>
              "a custom_type_fields entry only applies to those"
          ]
      end

    shape_line = "custom_type_fields entries must be #{@entry_shape}"

    for line <- target ++ spec_lines(module, specs, @config, shape_line), do: {module, line}
  end

  # ─────────────────────────────────────────────────────────────────
  # typescript_fields/0
  # ─────────────────────────────────────────────────────────────────

  # A NewType that inherits its subtype's typescript_fields/0 is checked
  # under its own name, its typescript_field_names/0 included, the label
  # naming the subtype.
  defp typescript_fields_offenders(modules) do
    for module <- modules,
        {:typescript_fields, specs} <- [CustomTypeFields.applicable_source(module)],
        label = typescript_fields_label(module),
        line <-
          spec_lines(
            module,
            specs,
            label,
            "#{label} must return a non-empty keyword list of field specs"
          ),
        do: {module, line}
  end

  defp typescript_fields_label(module) do
    case CustomTypeFields.inherited_from(module) do
      nil -> "typescript_fields/0"
      subtype -> "typescript_fields/0 of #{inspect(subtype)}"
    end
  end

  defp new_type?(module),
    do: Code.ensure_loaded?(module) and Ash.Type.NewType.new_type?(module)

  # ─────────────────────────────────────────────────────────────────
  # Field specs
  # ─────────────────────────────────────────────────────────────────

  # The lines for `specs`, the specs of `module`'s applicable source: their
  # shape; and once well formed, their types, then the client names of the
  # fields they declare.
  defp spec_lines(module, specs, label, shape_line) do
    case CustomTypeFields.spec_problems(specs) do
      [] ->
        case type_lines(specs) do
          [] -> scalar_lines(module, specs) ++ client_name_lines(module)
          lines -> lines
        end
        |> Enum.map(&"#{label}: #{&1}")

      problems ->
        Enum.map(problems, &problem_line(&1, specs, label, shape_line))
    end
  end

  defp problem_line(problem, specs, _label, shape_line) when problem in [:empty, :not_a_list],
    do: "#{shape_line}, got: #{inspect(specs)}"

  defp problem_line({:malformed_spec, spec}, _specs, _label, shape_line),
    do: "#{shape_line}, got: #{inspect(spec)}"

  defp problem_line(problem, _specs, label, _shape_line),
    do: "#{label}: #{field_problem(problem)}"

  defp field_problem({:missing_type, name}), do: "field #{inspect(name)} needs :type"

  defp field_problem({:duplicate, name}),
    do: "field #{inspect(name)} is declared more than once"

  defp field_problem({:unknown_option, name, key}) do
    allowed = Enum.map_join(CustomTypeFields.options(), ", ", &inspect/1)
    "field #{inspect(name)} has an unknown option #{inspect(key)} (allowed: #{allowed})"
  end

  defp field_problem({:invalid_option, name, key}),
    do: "field #{inspect(name)} has an invalid #{inspect(key)} (must be #{expected(key)})"

  defp expected(:constraints), do: "a keyword list"
  defp expected(:allow_nil?), do: "a boolean"
  defp expected(:description), do: "a string or nil"
  defp expected(:client_name), do: "a string"

  defp type_lines(specs) do
    for {name, opts} <- specs,
        not Ash.Type.ash_type?(Ash.Type.get_type(opts[:type])),
        do: "field #{inspect(name)} has type #{inspect(opts[:type])}, which is not an Ash type"
  end

  defp scalar_lines(module, specs) do
    for name <- CustomTypeFields.non_scalar_fields(module) do
      opts = Keyword.fetch!(specs, name)
      with_fields = if Keyword.has_key?(opts[:constraints] || [], :fields), do: " with fields"
      "field #{inspect(name)} has a non-scalar type #{inspect(opts[:type])}#{with_fields}"
    end
  end

  # The client names of the fields `module` declares: each an identifier, none
  # shared. Nothing when it declares none (a config entry for a type that isn't
  # map-like, reported on its own).
  defp client_name_lines(module) do
    fields = CustomTypeFields.fields(module) || []
    formatter = AshTypescript.output_field_formatter()
    named = Enum.map(fields, &{&1.name, CustomTypeFields.client_name(&1, formatter)})

    invalid =
      for {name, client_name} <- named, not NameValidation.identifier?(client_name) do
        "client name #{inspect(client_name)} of field #{inspect(name)} " <>
          "is not a TypeScript identifier"
      end

    client_names = Enum.map(named, &elem(&1, 1))

    shared =
      for client_name <- Enum.uniq(client_names -- Enum.uniq(client_names)) do
        names = for {name, ^client_name} <- named, do: inspect(name)

        "client name #{inspect(client_name)} is used by more than one field " <>
          "(#{Enum.join(names, ", ")})"
      end

    invalid ++ shared
  end

  # ─────────────────────────────────────────────────────────────────
  # Composite types (warning)
  # ─────────────────────────────────────────────────────────────────

  defp warn_composite_types(modules) do
    for module <- modules,
        CustomTypeFields.applicable_source(module) == :composite,
        names = CustomTypeFields.non_scalar_fields(module),
        names != [] do
      IO.warn(
        """
        AshTypescript: #{inspect(module)} is a composite type with non-scalar fields \
        (#{Enum.map_join(names, ", ", &inspect/1)}), so it
        stays selectable bare only in 0.19.x. 0.20 selects composite types by
        sub-field; see the 0.20 upgrade guide.\
        """,
        []
      )
    end
  end

  # ─────────────────────────────────────────────────────────────────
  # Error formatting
  # ─────────────────────────────────────────────────────────────────

  defp build_error(offenders, module) do
    listing =
      offenders
      |> Enum.group_by(&header(elem(&1, 0)), &elem(&1, 1))
      |> Enum.sort_by(&elem(&1, 0))
      |> Enum.map_join("\n\n", fn {header, lines} ->
        "  • #{header}\n" <> Enum.map_join(Enum.uniq(lines), "\n", &"      - #{&1}")
      end)

    Spark.Error.DslError.exception(
      module: module,
      path: [:typescript_rpc],
      message: """
      Invalid custom type field declarations found:

      #{listing}

      #{advice(offenders)}
      """
    )
  end

  defp header(@config), do: @config
  defp header(module), do: inspect(module)

  defp advice(offenders) do
    if Enum.any?(offenders, fn {_module, line} -> line =~ "has a non-scalar type" end) do
      """
      Declared fields of map-like custom types must have scalar types in 0.19.x
      (a typed map, struct, union, resource or another map-like type needs its own
      field selection). Use a scalar type, or remove the declaration: the type stays
      selectable bare until 0.20.\
      """
    else
      """
      Each declared field is `name: [type: …]`, with optional :constraints,
      :allow_nil?, :description and :client_name (a TypeScript identifier).\
      """
    end
  end
end
