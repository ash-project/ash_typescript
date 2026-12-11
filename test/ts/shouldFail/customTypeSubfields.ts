// SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs.contributors>
//
// SPDX-License-Identifier: MIT

// Sub-field selection of custom types with declared fields - shouldFail

import {
  listSubfieldItems,
  listSubfieldItemsDenied,
  listTodos,
  quotePalette,
  ListSubfieldItemsFields,
} from "../generated";
import { Money, UnifiedFieldSelection } from "../ash_types";

export const unknownSubfield = await listSubfieldItems({
  fields: [
    {
      // @ts-expect-error - "nope" is not a declared sub-field of Palette
      palette: ["nope"],
    },
  ],
});

export const undeclaredKey = await listSubfieldItems({
  fields: [
    {
      // @ts-expect-error - "internal" is in Coordinates values but not declared
      coords: ["internal"],
    },
  ],
});

export const internalName = await listSubfieldItems({
  fields: [
    {
      // @ts-expect-error - "accent" is the internal name; its client name is "accentColor"
      palette: ["accent"],
    },
  ],
});

export const notDeclaredPrimitive = await listSubfieldItems({
  fields: [
    {
      // @ts-expect-error - "name" is a string, which has no sub-fields
      name: ["amount"],
    },
  ],
});

export const undeclaredMapLikeType = await listTodos({
  fields: [
    {
      // @ts-expect-error - ColorPalette is map-like but declares no fields
      colorPalette: ["primary"],
    },
  ],
});

export const unselectedSubfield = await listSubfieldItems({
  fields: [{ price: ["amount"] }],
});

if (unselectedSubfield.success) {
  // @ts-expect-error - "currency" was not selected
  const currency: string = unselectedSubfield.data[0].price!.currency;
}

export const deniedCalculation = await listSubfieldItemsDenied({
  fields: [
    {
      // @ts-expect-error - "displayPalette" is denied by denied_loads
      displayPalette: ["primary"],
    },
  ],
});

export const unknownGenericSubfield = await quotePalette({
  // @ts-expect-error - "nope" is not a declared sub-field of Palette
  fields: ["nope"],
});

export const notDeclaredUnionMember = await listSubfieldItems({
  fields: [
    {
      choice: [
        {
          // @ts-expect-error - the "label" member is a string
          label: ["amount"],
        },
      ],
    },
  ],
});

export const notDeclaredTypedMapField = await listSubfieldItems({
  fields: [
    {
      details: [
        {
          // @ts-expect-error - the "note" field is a string
          note: ["amount"],
        },
      ],
    },
  ],
});

// A call infers its Fields type parameter from the literal, which skips
// excess-property checks (for relationship keys too); `satisfies` checks them.
export const unknownKeyNextToDeclaredKey = [
  {
    price: ["amount"],
    // @ts-expect-error - "nope" is not a field of SubfieldItem
    nope: ["id"],
  },
] satisfies ListSubfieldItemsFields;

// Non-null union fields (hand-written schema in the generated shape, as in
// shouldPass/customTypeSubfields.ts)
type UnionMembers = {
  __primitiveFields: "money" | "label";
  __customTypeFields: { money: { currency: string; amount: string } };
  money?: Money;
  label?: string;
};
type NonNullUnionSchema = {
  __type: "Resource";
  __primitiveFields: "id";
  id: string;
  choice: { __type: "Union" } & UnionMembers;
  choices: { __array: true; __type: "Union" } & UnionMembers;
};

export const unknownUnionMemberSubfield = [
  {
    choice: [
      {
        // @ts-expect-error - "nope" is not a declared sub-field of Money
        money: ["nope"],
      },
    ],
  },
] satisfies UnifiedFieldSelection<NonNullUnionSchema>[];

export const notDeclaredNonNullUnionMember = [
  {
    choices: [
      {
        // @ts-expect-error - the "label" member is a string
        label: ["amount"],
      },
    ],
  },
] satisfies UnifiedFieldSelection<NonNullUnionSchema>[];

export const newTypeUnknownSubfield = await listSubfieldItems({
  fields: [
    {
      // @ts-expect-error - "nope" is not a sub-field of PositiveMoney (Money's)
      positivePrice: ["nope"],
    },
  ],
});

export const newTypeSubtypeName = await listSubfieldItems({
  fields: [
    {
      // @ts-expect-error - BrandPalette names `accent` "highlight", not Palette's "accentColor"
      brandPalette: ["accentColor"],
    },
  ],
});

export const calculationWithArgsUnknownSubfield = await listSubfieldItems({
  fields: [
    {
      pickPrice: {
        args: { pick: "first" },
        // @ts-expect-error - "nope" is not a declared sub-field of Money
        fields: ["nope"],
      },
    },
  ],
});

export const calculationWithArgsSubtypeName = await listSubfieldItems({
  fields: [
    {
      pickBrandPalette: {
        args: { pick: "first" },
        // @ts-expect-error - BrandPalette names `accent` "highlight"
        fields: ["accentColor"],
      },
    },
  ],
});

export const calculationWithArgsNestedSubfield = await listSubfieldItems({
  fields: [
    {
      pickPalette: {
        args: { pick: "first" },
        // @ts-expect-error - declared sub-fields are scalars
        fields: [{ primary: ["x"] }],
      },
    },
  ],
});

export const calculationWithArgsMissingArgs = await listSubfieldItems({
  fields: [
    {
      // @ts-expect-error - the calculation needs its args
      pickPalette: { fields: ["primary"] },
    },
  ],
});
