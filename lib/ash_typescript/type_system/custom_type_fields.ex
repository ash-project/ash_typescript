# SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule AshTypescript.TypeSystem.CustomTypeFields do
  @moduledoc """
  The declared fields of map-like custom types, which make such a type
  selectable by sub-field (`{ price: ["amount"] }`) as well as bare.

  0.20 selects map-like custom types by the fields they declare. 0.19.4 reads
  the same declarations, so clients can move to the 0.20 selection before
  upgrading. Selecting such a field bare is untouched: its output stays as it
  was, and the type still needs its bare TypeScript type
  (`typescript_type_name/0`, a `type_mapping_overrides` entry, or Money's
  built-in).

  A custom type is **map-like** when its storage type at the default
  constraints (`Ash.Type.init(module, [])`) is `:map`, or `composite?/1` is
  true at them.

  `fields/1` reads the declared fields from the first of these sources that
  applies (0.20's precedence):

    1. `:config`: a `{module, specs}` entry in `config :ash_typescript,
       custom_type_fields: [...]` (for types you can't modify);
    2. `:typescript_fields`: the map-like type's `typescript_fields/0`,
       named by its `typescript_field_names/0`;
    3. `:builtin`: built-in `AshMoney.Types.Money` (`currency` string and
       `amount` decimal, both non-null);
    4. for an `Ash.Type.NewType` with none of these itself, sources 1-3 of
       its subtype (`Ash.Type.NewType.subtype_of/1`, the innermost type),
       its `typescript_field_names/0` winning over the subtype's (a config
       entry's fields keep the entry's client names only);
    5. `:composite`: the map-like type's `composite_types/1` at the default
       constraints, all non-null, named by `typescript_field_names/0` (a
       NewType's over its subtype's). Only when every one of them is scalar:
       a composite type with a non-scalar field declares nothing and stays
       selectable bare only.

  A field spec of sources 1 and 2 is `{name, opts}` with `type` (required),
  `constraints`, `allow_nil?` (default `true`), `description` and
  `client_name`. Malformed specs declare nothing, without falling through to
  a later source, and so does a config entry for a type that is neither
  map-like nor Money; the manifest verifiers report them.
  `storage_type/1`, `composite?/1` and `composite_types/1` are called at the
  default constraints; one that raises there counts as `false` (not map-like,
  not composite), so the type stays a scalar.

  Only a custom type the manifest can't classify can have declared fields
  (`declared?/1`): a `use Ash.Type` module, which it resolves to
  `kind: :unknown`, or a NewType over one, which it resolves to a
  `kind: :type_ref` whose definition is `kind: :unknown` (0.20 declares such
  a NewType through its subtype too). A NewType over a typed map, a struct or
  any other type the manifest classifies is never declared.
  """

  alias Ash.Info.Manifest.Generator.TypeResolver
  alias Ash.Info.Manifest.Type
  alias AshTypescript.FieldFormatter

  @money AshMoney.Types.Money

  @fields_kinds [:map, :keyword, :struct]
  @not_scalar_kinds [:union, :resource, :embedded_resource]

  @type field :: %{
          name: atom(),
          type: Type.t(),
          allow_nil?: boolean(),
          client_name: String.t() | nil
        }

  @type source :: :config | :typescript_fields | :builtin | :composite

  @doc "The fields `module` declares, or `nil` (see the module doc)."
  @spec fields(module()) :: [field()] | nil
  def fields(module) do
    case declaration(module) do
      {_source, fields} -> fields
      nil -> nil
    end
  end

  @doc "The source of the fields `module` declares, or `nil` when it declares none."
  @spec source(module()) :: source() | nil
  def source(module) do
    case declaration(module) do
      {source, _fields} -> source
      nil -> nil
    end
  end

  @doc """
  Whether a resolved manifest type is a custom type with declared fields: a
  `kind: :unknown` type whose module declares fields. `false` for arrays,
  type references, `nil` and anything else.
  """
  @spec declared?(term()) :: boolean()
  def declared?(type), do: declared_fields(type) != nil

  @doc "Whether a resolved manifest type is declared (`declared?/1`) or an array of one."
  @spec declared_or_array?(term()) :: boolean()
  def declared_or_array?(type), do: fields_of(type) != nil

  @doc """
  The declared fields of a resolved manifest type (`declared?/1`), or of an
  array's item type, or `nil`.
  """
  @spec fields_of(term()) :: [field()] | nil
  def fields_of(%Type{kind: :array, item_type: item_type}), do: declared_fields(item_type)
  def fields_of(type), do: declared_fields(type)

  defp declared_fields(%Type{kind: :unknown, module: module})
       when is_atom(module) and module != nil,
       do: fields(module)

  defp declared_fields(%Type{kind: :type_ref, module: module})
       when is_atom(module) and module != nil do
    if new_type_over_custom_type?(module), do: fields(module)
  end

  defp declared_fields(_type), do: nil

  @doc """
  The client name of a declared field: its explicit client name, else the
  name the formatter makes of its name.
  """
  @spec client_name(field(), term()) :: String.t()
  def client_name(%{client_name: client_name}, _formatter) when is_binary(client_name),
    do: client_name

  def client_name(%{name: name}, formatter), do: FieldFormatter.format_field_name(name, formatter)

  @doc """
  The field name a requested sub-field name stands for.

  A string equal to a field's client name (`client_name/2` under `formatter`)
  is that field's name; any other string stays unchanged, so it fails as an
  unknown field without creating an atom. Only client names select, as in
  0.20, so a request that works on 0.19.4 works on 0.20. Atoms (internal
  names) pass through.
  """
  @spec resolve_requested(String.t() | atom(), [field()], term()) :: atom() | String.t()
  def resolve_requested(name, _fields, _formatter) when is_atom(name), do: name

  def resolve_requested(name, fields, formatter) when is_binary(name) do
    case Enum.find(fields, &(client_name(&1, formatter) == name)) do
      %{name: field_name} -> field_name
      nil -> name
    end
  end

  @doc """
  Whether `module` is a map-like custom type: an Ash type whose storage type at
  the default constraints is `:map`, or that is composite at them.
  """
  @spec map_like?(term()) :: boolean()
  def map_like?(module) when is_atom(module) do
    if ash_type?(module) do
      constraints = default_constraints(module)

      safe_callback(fn -> Ash.Type.storage_type(module, constraints) == :map end) or
        safe_callback(fn -> Ash.Type.composite?(module, constraints) end)
    else
      false
    end
  end

  def map_like?(_module), do: false

  @doc """
  Whether a resolved manifest type is scalar, as a declared field's type must
  be.

  Not scalar: a type with fields (map, keyword, struct, tuple), a struct over a
  resource, a union, a resource or embedded resource, a type reference whose
  definition is one of those, and a map-like custom type. Everything else is
  scalar, arrays when their items are, unconstrained `:map` and `:term`
  included.
  """
  @spec scalar?(Type.t()) :: boolean()
  def scalar?(%Type{kind: kind, fields: [_ | _]}) when kind in @fields_kinds, do: false
  def scalar?(%Type{kind: :tuple, element_types: [_ | _]}), do: false
  def scalar?(%Type{kind: kind}) when kind in @not_scalar_kinds, do: false
  def scalar?(%Type{kind: :array, item_type: item_type}), do: scalar?(item_type)

  def scalar?(%Type{kind: :type_ref, module: module}),
    do: scalar?(TypeResolver.resolve_definition(module))

  def scalar?(%Type{kind: :unknown, module: module}), do: not map_like?(module)
  def scalar?(%Type{}), do: true

  @doc """
  The names of the fields `module`'s applicable source declares whose types
  aren't scalar (`scalar?/1`), in order: for the manifest verifiers. Specs
  without a type are skipped; built-in Money has none.
  """
  @spec non_scalar_fields(module()) :: [atom()]
  def non_scalar_fields(module) do
    module
    |> raw_specs()
    |> Enum.flat_map(fn
      {name, type, constraints} ->
        if scalar?(TypeResolver.resolve(type, constraints)), do: [], else: [name]

      {:malformed, _spec} ->
        []
    end)
  end

  @doc """
  The source that applies to `module`, in 0.20's precedence, with its raw
  specs, whether it then declares anything or not: `{:config, specs}` when
  the config has an entry for it, `{:typescript_fields, specs}` for a
  map-like type exporting `typescript_fields/0`, `:builtin` for Money; for a
  NewType with none of these, its subtype's (`inherited_from/1`); and
  `:composite` otherwise (which declares nothing for a type that isn't
  composite).
  """
  @spec applicable_source(module()) ::
          {:config, term()} | {:typescript_fields, term()} | :builtin | :composite
  def applicable_source(module) do
    case resolve_source(module) do
      {:own, source} -> source
      {:inherited, _subtype, source} -> source
      :composite -> :composite
    end
  end

  @doc """
  The subtype a NewType takes its source from (`applicable_source/1`): its
  subtype (`Ash.Type.NewType.subtype_of/1`) when the NewType has no config
  entry, `typescript_fields/0` or built-in fields of its own and the subtype
  has one of those; else `nil`.
  """
  @spec inherited_from(module()) :: module() | nil
  def inherited_from(module) do
    case resolve_source(module) do
      {:inherited, subtype, _source} -> subtype
      _other -> nil
    end
  end

  # {:own, source} | {:inherited, subtype, source} | :composite, for a source
  # {:config, specs} | {:typescript_fields, specs} | :builtin: `module`'s own
  # source, else its subtype's when it is a NewType, else composite_types/1.
  defp resolve_source(module) do
    with :none <- own_source(module),
         {subtype, source} <- inherited_source(module) do
      {:inherited, subtype, source}
    else
      nil -> :composite
      source -> {:own, source}
    end
  end

  # {:config, specs} | {:typescript_fields, specs} | :builtin | :none
  defp own_source(module) do
    case config_entry(module) do
      {:ok, specs} ->
        {:config, specs}

      :error ->
        cond do
          typescript_fields?(module) -> {:typescript_fields, module.typescript_fields()}
          module == @money -> :builtin
          true -> :none
        end
    end
  end

  # {subtype, source} for a NewType whose subtype has a source of its own.
  defp inherited_source(module) do
    with true <- new_type?(module),
         subtype when subtype != module <- Ash.Type.NewType.subtype_of(module),
         source when source != :none <- own_source(subtype) do
      {subtype, source}
    else
      _ -> nil
    end
  end

  # {source, fields} | nil
  defp declaration(module) when is_atom(module) and module != nil do
    case resolve_source(module) do
      {:own, source} -> declare(source, module, field_names_of([module]))
      {:inherited, subtype, source} -> declare(source, subtype, field_names_of([subtype, module]))
      :composite -> composite(module)
    end
  end

  defp declaration(_module), do: nil

  # A config entry's fields keep the entry's client names only.
  defp declare({:config, specs}, owner, _names),
    do: if(config_target?(owner), do: from_specs(:config, specs, %{}))

  defp declare({:typescript_fields, specs}, _owner, names),
    do: from_specs(:typescript_fields, specs, names)

  defp declare(:builtin, _owner, names), do: {:builtin, money_fields(names)}

  defp config_entry(module) do
    Enum.find_value(AshTypescript.custom_type_fields(), :error, fn
      {^module, specs} -> {:ok, specs}
      _entry -> nil
    end)
  end

  @doc """
  Whether a `custom_type_fields` entry for `module` applies: `module` is
  Money, or a map-like (`map_like?/1`) custom type the manifest can't
  classify (its definition resolves to `kind: :unknown`, as `declared?/1`
  requires), a NewType over one included. Ash's own map-like types (`:map`,
  `:struct`) resolve to their own kinds, so an entry for one, or for any
  other module, declares nothing.
  """
  @spec config_target?(term()) :: boolean()
  def config_target?(module) do
    module == @money or
      (map_like?(module) and TypeResolver.resolve_definition(module).kind == :unknown)
  end

  # Whether `module` is a NewType over a custom type the manifest can't
  # classify: its definition resolves to `kind: :unknown`.
  defp new_type_over_custom_type?(module) do
    new_type?(module) and TypeResolver.resolve_definition(module).kind == :unknown
  end

  defp typescript_fields?(module),
    do: map_like?(module) and function_exported?(module, :typescript_fields, 0)

  # `names` maps field names to client names that win over the specs' own.
  defp from_specs(source, specs, names) do
    if well_formed?(specs) do
      fields =
        Enum.map(specs, fn {name, opts} ->
          %{
            name: name,
            type: TypeResolver.resolve(opts[:type], opts[:constraints] || []),
            allow_nil?: Keyword.get(opts, :allow_nil?, true),
            client_name: names[name] || opts[:client_name]
          }
        end)

      {source, fields}
    end
  end

  defp money_fields(names) do
    [
      %{
        name: :currency,
        type: TypeResolver.resolve(Ash.Type.String, []),
        allow_nil?: false,
        client_name: names[:currency]
      },
      %{
        name: :amount,
        type: TypeResolver.resolve(Ash.Type.Decimal, []),
        allow_nil?: false,
        client_name: names[:amount]
      }
    ]
  end

  defp composite(module) do
    with specs when specs != [] <- composite_specs(module),
         false <- Enum.any?(specs, &match?({:malformed, _entry}, &1)),
         names = field_names_of([Ash.Type.NewType.subtype_of(module), module]),
         fields = Enum.map(specs, &composite_field(&1, names)),
         true <- Enum.all?(fields, &scalar?(&1.type)) do
      {:composite, fields}
    else
      _ -> nil
    end
  end

  defp composite_field({name, type, constraints}, names) do
    %{
      name: name,
      type: TypeResolver.resolve(type, constraints),
      allow_nil?: false,
      client_name: names[name]
    }
  end

  # The composite_types/1 entries as {name, type, constraints} (or
  # {:malformed, entry}), or [] when the type isn't composite at its default
  # constraints.
  defp composite_specs(module) do
    with true <- ash_type?(module),
         constraints = default_constraints(module),
         true <- safe_callback(fn -> Ash.Type.composite?(module, constraints) end),
         types when is_list(types) <-
           safe_callback(fn -> Ash.Type.composite_types(module, constraints) end) do
      Enum.map(types, fn
        {name, _storage_key, type, constraints} when is_list(constraints) ->
          {name, type, constraints}

        {name, type, constraints} when is_list(constraints) ->
          {name, type, constraints}

        other ->
          {:malformed, other}
      end)
    else
      _ -> []
    end
  end

  # The specs of the source that applies to `module`, whether it applies or
  # not (a config entry for a type that isn't map-like, a composite type with
  # non-scalar fields), as {name, type, constraints}, or {:malformed, entry}.
  defp raw_specs(module) do
    case applicable_source(module) do
      {_source, specs} -> spec_triples(specs)
      :builtin -> []
      :composite -> composite_specs(module)
    end
  end

  defp spec_triples(specs) when is_list(specs) do
    Enum.map(specs, fn
      {name, opts} = spec when is_atom(name) and is_list(opts) ->
        with true <- Keyword.keyword?(opts),
             {:ok, type} <- Keyword.fetch(opts, :type),
             constraints = Keyword.get(opts, :constraints, []),
             true <- Keyword.keyword?(constraints) do
          {name, type, constraints}
        else
          _ -> {:malformed, spec}
        end

      other ->
        {:malformed, other}
    end)
  end

  defp spec_triples(_specs), do: []

  # ── specs ──────────────────────────────────────────────────────

  @options [:type, :constraints, :allow_nil?, :description, :client_name]

  @typedoc "Why field specs of sources 1 and 2 are malformed (`spec_problems/1`)."
  @type spec_problem ::
          :empty
          | :not_a_list
          | {:malformed_spec, term()}
          | {:missing_type, atom()}
          | {:unknown_option, atom(), term()}
          | {:invalid_option, atom(), atom()}
          | {:duplicate, atom()}

  @doc """
  The problems of the field specs of a `custom_type_fields` entry or a
  `typescript_fields/0` result, in order; `[]` when they are well formed and
  so declare fields.

  Well formed: a non-empty list of `{atom, keyword}` specs, each with
  `:type`, and otherwise only `:constraints` (a keyword list), `:allow_nil?`
  (a boolean), `:description` (a string or `nil`) and `:client_name` (a
  string), with no name declared twice.
  """
  @spec spec_problems(term()) :: [spec_problem()]
  def spec_problems([]), do: [:empty]

  def spec_problems(specs) when is_list(specs) do
    problems = Enum.flat_map(specs, &spec_problems_of/1)

    names = for {name, _opts} <- specs, is_atom(name), do: name
    duplicates = for name <- Enum.uniq(names -- Enum.uniq(names)), do: {:duplicate, name}

    problems ++ duplicates
  end

  def spec_problems(_specs), do: [:not_a_list]

  @doc "The options a field spec of sources 1 and 2 accepts."
  @spec options() :: [atom()]
  def options, do: @options

  defp well_formed?(specs), do: spec_problems(specs) == []

  defp spec_problems_of({name, opts} = spec) when is_atom(name) and is_list(opts) do
    if Keyword.keyword?(opts) do
      missing_type = if Keyword.has_key?(opts, :type), do: [], else: [{:missing_type, name}]
      missing_type ++ Enum.flat_map(opts, &option_problems(name, &1))
    else
      [{:malformed_spec, spec}]
    end
  end

  defp spec_problems_of(spec), do: [{:malformed_spec, spec}]

  defp option_problems(name, {key, value}) do
    cond do
      key not in @options -> [{:unknown_option, name, key}]
      valid_option?(key, value) -> []
      true -> [{:invalid_option, name, key}]
    end
  end

  defp valid_option?(:type, _type), do: true
  defp valid_option?(:constraints, constraints), do: Keyword.keyword?(constraints)
  defp valid_option?(:allow_nil?, allow_nil?), do: is_boolean(allow_nil?)
  defp valid_option?(:description, description), do: is_binary(description) or is_nil(description)
  defp valid_option?(:client_name, client_name), do: is_binary(client_name)

  # ── helpers ──────────────────────────────────────────────────────

  # The typescript_field_names/0 of `modules`, merged: later ones win.
  defp field_names_of(modules) do
    Enum.reduce(modules, %{}, &Map.merge(&2, AshTypescript.Helpers.typescript_field_names(&1)))
  end

  defp new_type?(module), do: ash_type?(module) and Ash.Type.NewType.new_type?(module)

  defp default_constraints(module) do
    case Ash.Type.init(module, []) do
      {:ok, constraints} -> constraints
      _ -> []
    end
  end

  defp ash_type?(module), do: Code.ensure_loaded?(module) and Ash.Type.ash_type?(module)

  # A type callback called at the default constraints, which 0.19.3 never
  # did for most types: one that needs its real constraints may raise, which
  # counts as `false` rather than failing manifest compilation.
  defp safe_callback(fun) do
    fun.()
  rescue
    _error -> false
  end
end
