// SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs.contributors>
//
// SPDX-License-Identifier: MIT

// Sub-field selection of custom types with declared fields - shouldPass
//
// One custom type per field source (SubfieldItem): Money (built-in, `price`),
// Palette (typescript_fields/0, `palette`), Coordinates (custom_type_fields
// config, `coords`) and CompositePoint (composite_types/1, `point`). A bare
// selection infers the bare type; a sub-field selection infers an object of
// the selected sub-fields, typed from their declarations.

import {
  listSubfieldItems,
  listSubfieldItemsDenied,
  quotePrice,
  quotePalette,
  quoteCoords,
  quotePoint,
  quotePrices,
  quotePalettes,
  quoteCoordsList,
  quotePoints,
  quoteSummary,
  quotePair,
  quotePositivePrice,
  quoteGridPoints,
  InferQuotePriceResult,
  InferQuotePointsResult,
  SubfieldItemSelectionResult,
  subfieldItemSelection,
} from "../generated";
import { InferResult, Money, UnifiedFieldSelection } from "../ash_types";
import * as CustomTypes from "../customTypes";

// Exact type equality: unlike mutual assignability, `any`, optional keys and
// widened types don't pass.
type Equal<A, B> =
  (<T>() => T extends A ? 1 : 2) extends <T>() => T extends B ? 1 : 2
    ? true
    : false;

type MoneyFields = { currency: string; amount: string };
type PaletteFields = { primary: string; accentColor: string | null };
type CoordsFields = {
  lat: number;
  lng: number;
  recordedOn: string | null;
  recordedAt: string | null;
  source: string | null;
  accuracyMeters: string | null;
};
type PointFields = { x: number; y: number };

// Bare selection: the 0.19.3 types
export const bare = await listSubfieldItems({
  fields: ["id", "price", "palette", "coords", "point"],
});

if (bare.success) {
  const item = bare.data[0];
  const _price: Equal<typeof item.price, Money | null> = true;
  const _palette: Equal<typeof item.palette, CustomTypes.Palette | null> = true;
  const _coords: Equal<typeof item.coords, CustomTypes.Coordinates | null> =
    true;
  const _point: Equal<typeof item.point, CustomTypes.CompositePoint | null> =
    true;
}

// Every sub-field
export const allSubfields = await listSubfieldItems({
  fields: [
    { price: ["currency", "amount"] },
    { palette: ["primary", "accentColor"] },
    {
      coords: [
        "lat",
        "lng",
        "recordedOn",
        "recordedAt",
        "source",
        "accuracyMeters",
      ],
    },
    { point: ["x", "y"] },
  ],
});

if (allSubfields.success) {
  const item = allSubfields.data[0];
  const _price: Equal<typeof item.price, MoneyFields | null> = true;
  const _palette: Equal<typeof item.palette, PaletteFields | null> = true;
  const _coords: Equal<typeof item.coords, CoordsFields | null> = true;
  const _point: Equal<typeof item.point, PointFields | null> = true;
}

// One sub-field
export const oneSubfield = await listSubfieldItems({
  fields: [
    { price: ["amount"] },
    { palette: ["accentColor"] },
    { coords: ["recordedAt"] },
    { point: ["x"] },
  ],
});

if (oneSubfield.success) {
  const item = oneSubfield.data[0];
  const _price: Equal<typeof item.price, { amount: string } | null> = true;
  const _palette: Equal<
    typeof item.palette,
    { accentColor: string | null } | null
  > = true;
  const _coords: Equal<
    typeof item.coords,
    { recordedAt: string | null } | null
  > = true;
  const _point: Equal<typeof item.point, { x: number } | null> = true;
}

// Several keys in one selection object
export const oneObject = await listSubfieldItems({
  fields: [{ price: ["amount"], palette: ["primary"] }],
});

if (oneObject.success) {
  const item = oneObject.data[0];
  const _price: Equal<typeof item.price, { amount: string } | null> = true;
  const _palette: Equal<typeof item.palette, { primary: string } | null> = true;
}

// Array fields
export const arrays = await listSubfieldItems({
  fields: [
    { prices: ["amount"] },
    { palettes: ["accentColor"] },
    { coordsList: ["recordedAt"] },
    { points: ["x"] },
  ],
});

if (arrays.success) {
  const item = arrays.data[0];
  const _prices: Equal<typeof item.prices, Array<{ amount: string }> | null> =
    true;
  const _palettes: Equal<
    typeof item.palettes,
    Array<{ accentColor: string | null }> | null
  > = true;
  const _coordsList: Equal<
    typeof item.coordsList,
    Array<{ recordedAt: string | null }> | null
  > = true;
  const _points: Equal<typeof item.points, Array<{ x: number }> | null> = true;
}

// Inside a typed map (`details`) and a typed struct (`summary`)
export const typedMaps = await listSubfieldItems({
  fields: [
    {
      details: [
        { price: ["amount"] },
        { palette: ["accentColor"] },
        { coords: ["recordedAt"] },
        { point: ["x"] },
        "note",
      ],
    },
    { summary: [{ price: ["amount"], palette: ["accentColor"] }, "point"] },
  ],
});

if (typedMaps.success) {
  const details = typedMaps.data[0].details!;
  const _price: Equal<typeof details.price, { amount: string } | null> = true;
  const _palette: Equal<
    typeof details.palette,
    { accentColor: string | null } | null
  > = true;
  const _coords: Equal<
    typeof details.coords,
    { recordedAt: string | null } | null
  > = true;
  const _point: Equal<typeof details.point, { x: number } | null> = true;
  const _note: Equal<typeof details.note, string | null> = true;

  const summary = typedMaps.data[0].summary!;
  const _summaryPrice: Equal<typeof summary.price, { amount: string } | null> =
    true;
  const _summaryPalette: Equal<
    typeof summary.palette,
    { accentColor: string | null } | null
  > = true;
  const _summaryPoint: Equal<
    typeof summary.point,
    CustomTypes.CompositePoint | null
  > = true;
}

// As a union member (`choice`): optional members keep `| undefined`, as a
// bare member does
export const unionMembers = await listSubfieldItems({
  fields: [
    {
      choice: [
        { money: ["amount"] },
        { palette: ["accentColor"] },
        { coords: ["recordedAt"] },
        "point",
        "label",
      ],
    },
  ],
});

if (unionMembers.success) {
  const choice = unionMembers.data[0].choice!;
  const _money: Equal<typeof choice.money, { amount: string } | undefined> =
    true;
  const _palette: Equal<
    typeof choice.palette,
    { accentColor: string | null } | undefined
  > = true;
  const _coords: Equal<
    typeof choice.coords,
    { recordedAt: string | null } | undefined
  > = true;
  const _point: Equal<
    typeof choice.point,
    CustomTypes.CompositePoint | undefined
  > = true;
}

// In an embedded resource (`tag`) and through a relationship (`offers`)
export const nestedResources = await listSubfieldItems({
  fields: [
    {
      tag: [{ price: ["amount"], palette: ["accentColor"] }, "label"],
      offers: [{ coords: ["recordedAt"], point: ["x"] }, "id"],
    },
  ],
});

if (nestedResources.success) {
  const tag = nestedResources.data[0].tag!;
  const _tagPrice: Equal<typeof tag.price, { amount: string } | null> = true;
  const _tagPalette: Equal<
    typeof tag.palette,
    { accentColor: string | null } | null
  > = true;

  const offer = nestedResources.data[0].offers[0];
  const _offerCoords: Equal<
    typeof offer.coords,
    { recordedAt: string | null } | null
  > = true;
  const _offerPoint: Equal<typeof offer.point, { x: number } | null> = true;
  const _offerId: Equal<typeof offer.id, string> = true;
}

// Calculations and aggregates (Money)
export const calculationsAndAggregates = await listSubfieldItems({
  fields: [
    { displayPrice: ["amount"] },
    { firstOfferPrice: ["currency"] },
    { offerPrices: ["amount"] },
    "displayPalette",
  ],
});

if (calculationsAndAggregates.success) {
  const item = calculationsAndAggregates.data[0];
  const _display: Equal<typeof item.displayPrice, { amount: string } | null> =
    true;
  const _first: Equal<
    typeof item.firstOfferPrice,
    { currency: string } | null
  > = true;
  const _list: Equal<typeof item.offerPrices, Array<{ amount: string }>> = true;
  const _bare: Equal<typeof item.displayPalette, CustomTypes.Palette | null> =
    true;
}

// A declared key next to a relationship in one selection object
export const mixedObject = await listSubfieldItems({
  fields: [{ price: ["amount"], offers: ["id"] }],
});

if (mixedObject.success) {
  const item = mixedObject.data[0];
  const _price: Equal<typeof item.price, { amount: string } | null> = true;
  const _offers: Equal<typeof item.offers, Array<{ id: string }>> = true;
}

// Bare and sub-field selections in one list
export const mixedList = await listSubfieldItems({
  fields: ["palette", { prices: ["amount"] }],
});

if (mixedList.success) {
  const item = mixedList.data[0];
  const _palette: Equal<typeof item.palette, CustomTypes.Palette | null> = true;
  const _prices: Equal<typeof item.prices, Array<{ amount: string }> | null> =
    true;
}

// Typed query
type SelectionItem = SubfieldItemSelectionResult[number];
const _typedQueryPalette: Equal<
  SelectionItem["palette"],
  { accentColor: string | null } | null
> = true;
const _typedQueryPrice: Equal<SelectionItem["price"], MoneyFields | null> =
  true;
const _typedQueryBrandPalette: Equal<
  SelectionItem["brandPalette"],
  { highlight: string | null } | null
> = true;
const _typedQueryPickPalette: Equal<
  SelectionItem["pickPalette"],
  { accentColor: string | null } | null
> = true;
const _typedQueryOffers: Equal<
  SelectionItem["offers"],
  Array<{ price: { amount: string } | null }>
> = true;

export const refetchWithTypedQuery = await listSubfieldItems({
  fields: subfieldItemSelection,
});

// Restricted schema: a declared field stays selectable by sub-field
export const restricted = await listSubfieldItemsDenied({
  fields: ["id", { palette: ["primary"] }],
});

if (restricted.success) {
  const item = restricted.data[0];
  const _palette: Equal<typeof item.palette, { primary: string } | null> = true;
}

// Generic actions: no fields infers the bare type, fields the selection
export const quotedPriceBare = await quotePrice({});
export const quotedPrice = await quotePrice({ fields: ["amount"] });
export const quotedPaletteBare = await quotePalette({});
export const quotedPaletteEmpty = await quotePalette({ fields: [] });
export const quotedPalette = await quotePalette({ fields: ["accentColor"] });
export const quotedCoords = await quoteCoords({ fields: ["recordedAt"] });
export const quotedPoint = await quotePoint({ fields: ["x"] });
export const quotedPrices = await quotePrices({ fields: ["amount"] });
export const quotedPalettes = await quotePalettes({ fields: ["primary"] });
export const quotedCoordsList = await quoteCoordsList({ fields: ["lat"] });
export const quotedPointsBare = await quotePoints({});
export const quotedPoints = await quotePoints({ fields: ["x"] });
export const quotedSummary = await quoteSummary({
  fields: [{ palette: ["accentColor"] }, "note"],
});

if (
  quotedPriceBare.success &&
  quotedPrice.success &&
  quotedPaletteBare.success &&
  quotedPaletteEmpty.success &&
  quotedPalette.success &&
  quotedCoords.success &&
  quotedPoint.success &&
  quotedPrices.success &&
  quotedPalettes.success &&
  quotedCoordsList.success &&
  quotedPointsBare.success &&
  quotedPoints.success &&
  quotedSummary.success
) {
  const _priceBare: Equal<typeof quotedPriceBare.data, Money> = true;
  const _price: Equal<typeof quotedPrice.data, { amount: string }> = true;
  const _paletteBare: Equal<
    typeof quotedPaletteBare.data,
    CustomTypes.Palette
  > = true;
  const _paletteEmpty: Equal<
    typeof quotedPaletteEmpty.data,
    CustomTypes.Palette
  > = true;
  const _palette: Equal<
    typeof quotedPalette.data,
    { accentColor: string | null }
  > = true;
  const _coords: Equal<
    typeof quotedCoords.data,
    { recordedAt: string | null }
  > = true;
  const _point: Equal<typeof quotedPoint.data, { x: number }> = true;
  const _prices: Equal<
    typeof quotedPrices.data,
    Array<{ amount: string }>
  > = true;
  const _palettes: Equal<
    typeof quotedPalettes.data,
    Array<{ primary: string }>
  > = true;
  const _coordsList: Equal<
    typeof quotedCoordsList.data,
    Array<{ lat: number }>
  > = true;
  const _pointsBare: Equal<
    typeof quotedPointsBare.data,
    Array<CustomTypes.CompositePoint>
  > = true;
  const _points: Equal<typeof quotedPoints.data, Array<{ x: number }>> = true;
  const _summaryPalette: Equal<
    typeof quotedSummary.data.palette,
    { accentColor: string | null }
  > = true;
  const _summaryNote: Equal<typeof quotedSummary.data.note, string | null> =
    true;
}

// Inside a tuple
export const quotedPair = await quotePair({
  fields: [{ price: ["amount"] }, "count"],
});
export const quotedPairBare = await quotePair({ fields: ["price"] });

if (quotedPair.success && quotedPairBare.success) {
  const _pairPrice: Equal<typeof quotedPair.data.price, { amount: string }> =
    true;
  const _pairCount: Equal<typeof quotedPair.data.count, number> = true;
  const _pairBare: Equal<typeof quotedPairBare.data.price, Money> = true;
}

// The result types without a type argument are the bare types, as in 0.19.3
// (`InferQuotePriceResult` was `Money`)
const _inferPriceBare: Equal<InferQuotePriceResult, Money> = true;
const _inferPointsBare: Equal<
  InferQuotePointsResult,
  Array<CustomTypes.CompositePoint>
> = true;

// Non-null union fields, single and array: no fixture has one, so the schema
// is written by hand in the generated shape
type UnionMarker = { money: MoneyFields; palette: PaletteFields };
type UnionMembers = {
  __primitiveFields: "money" | "palette" | "label";
  __customTypeFields: UnionMarker;
  money?: Money;
  palette?: CustomTypes.Palette;
  label?: string;
};
type NonNullUnionSchema = {
  __type: "Resource";
  __primitiveFields: "id";
  id: string;
  choice: { __type: "Union" } & UnionMembers;
  choices: { __array: true; __type: "Union" } & UnionMembers;
};
type NonNullUnionFields = [
  "id",
  { choice: [{ money: ["amount"] }, "label"] },
  { choices: [{ palette: ["accentColor"] }, "money"] },
];
const _nonNullUnionSelection: NonNullUnionFields extends UnifiedFieldSelection<NonNullUnionSchema>[]
  ? true
  : false = true;
type NonNullUnionResult = InferResult<NonNullUnionSchema, NonNullUnionFields>;
const _nonNullUnionMoney: Equal<
  NonNullUnionResult["choice"]["money"],
  { amount: string } | undefined
> = true;
const _nonNullUnionLabel: Equal<
  NonNullUnionResult["choice"]["label"],
  string | undefined
> = true;
const _nonNullUnionArrayPalette: Equal<
  NonNullUnionResult["choices"][number]["palette"],
  { accentColor: string | null } | undefined
> = true;
const _nonNullUnionArrayMoney: Equal<
  NonNullUnionResult["choices"][number]["money"],
  Money | undefined
> = true;

// NewTypes over the declared types (PositiveMoney, BrandPalette,
// PreciseCoordinates, GridPoint) inherit their subtypes' sub-fields;
// BrandPalette's own typescript_field_names/0 renames `accent` to `highlight`.
// Bare, they keep their 0.19.3 types (their typescript_type_name/0).
type BrandPaletteFields = { primary: string; highlight: string | null };

export const newTypesBare = await listSubfieldItems({
  fields: ["positivePrice", "brandPalette", "preciseCoords", "gridPoints"],
});

if (newTypesBare.success) {
  const item = newTypesBare.data[0];
  const _price: Equal<
    typeof item.positivePrice,
    CustomTypes.PositiveMoney | null
  > = true;
  const _palette: Equal<typeof item.brandPalette, CustomTypes.Palette | null> =
    true;
  const _coords: Equal<
    typeof item.preciseCoords,
    CustomTypes.Coordinates | null
  > = true;
  const _points: Equal<
    typeof item.gridPoints,
    Array<CustomTypes.CompositePoint> | null
  > = true;
}

export const newTypesNested = await listSubfieldItems({
  fields: [
    { positivePrice: ["currency", "amount"] },
    { brandPalette: ["primary", "highlight"] },
    { preciseCoords: ["lat", "accuracyMeters"] },
    { gridPoints: ["x"] },
    { details: [{ positivePrice: ["amount"] }, "note"] },
  ],
});

if (newTypesNested.success) {
  const item = newTypesNested.data[0];
  const _price: Equal<typeof item.positivePrice, MoneyFields | null> = true;
  const _palette: Equal<typeof item.brandPalette, BrandPaletteFields | null> =
    true;
  const _coords: Equal<
    typeof item.preciseCoords,
    { lat: number; accuracyMeters: string | null } | null
  > = true;
  const _points: Equal<typeof item.gridPoints, Array<{ x: number }> | null> =
    true;
  const _details: Equal<
    NonNullable<typeof item.details>["positivePrice"],
    { amount: string } | null
  > = true;
}

export const quotedPositivePrice = await quotePositivePrice({
  fields: ["amount"],
});
export const quotedPositivePriceBare = await quotePositivePrice({});
export const quotedGridPoints = await quoteGridPoints({ fields: ["y"] });

if (
  quotedPositivePrice.success &&
  quotedPositivePriceBare.success &&
  quotedGridPoints.success
) {
  const _quoted: Equal<typeof quotedPositivePrice.data, { amount: string }> =
    true;
  const _bare: Equal<
    typeof quotedPositivePriceBare.data,
    CustomTypes.PositiveMoney
  > = true;
  const _points: Equal<
    typeof quotedGridPoints.data,
    Array<{ y: number }>
  > = true;
}

// Calculations with arguments returning a declared type (or an array of
// one): `{ args }` infers the bare type, `{ args, fields }` the selected
// sub-fields, for every source.
export const calculationsWithArgsBare = await listSubfieldItems({
  fields: [
    { pickPrice: { args: { pick: "first" } } },
    { pickPalette: { args: { pick: "first" } } },
    { pickPoints: { args: { pick: "first" } } },
    { pickBrandPalette: { args: { pick: "first" } } },
  ],
});

if (calculationsWithArgsBare.success) {
  const item = calculationsWithArgsBare.data[0];
  const _price: Equal<typeof item.pickPrice, Money | null> = true;
  const _palette: Equal<typeof item.pickPalette, CustomTypes.Palette | null> =
    true;
  const _points: Equal<
    typeof item.pickPoints,
    Array<CustomTypes.CompositePoint> | null
  > = true;
  const _brandPalette: Equal<
    typeof item.pickBrandPalette,
    CustomTypes.Palette | null
  > = true;
}

export const calculationsWithArgs = await listSubfieldItems({
  fields: [
    { pickPrice: { args: { pick: "first" }, fields: ["amount"] } },
    {
      pickPalette: {
        args: { pick: "second" },
        fields: ["primary", "accentColor"],
      },
    },
    { pickCoords: { args: { pick: "first" }, fields: ["lat", "recordedAt"] } },
    { pickPoints: { args: { pick: "first" }, fields: ["x"] } },
    { pickPositivePrices: { args: { pick: "first" }, fields: ["currency"] } },
    { pickBrandPalette: { args: { pick: "first" }, fields: ["highlight"] } },
    {
      pickPreciseCoords: {
        args: { pick: "first" },
        fields: ["accuracyMeters"],
      },
    },
    { pickGridPoint: { args: { pick: "first" }, fields: ["y"] } },
  ],
});

if (calculationsWithArgs.success) {
  const item = calculationsWithArgs.data[0];
  const _price: Equal<typeof item.pickPrice, { amount: string } | null> = true;
  const _palette: Equal<typeof item.pickPalette, PaletteFields | null> = true;
  const _coords: Equal<
    typeof item.pickCoords,
    { lat: number; recordedAt: string | null } | null
  > = true;
  const _points: Equal<typeof item.pickPoints, Array<{ x: number }> | null> =
    true;
  const _positivePrices: Equal<
    typeof item.pickPositivePrices,
    Array<{ currency: string }> | null
  > = true;
  const _brandPalette: Equal<
    typeof item.pickBrandPalette,
    { highlight: string | null } | null
  > = true;
  const _preciseCoords: Equal<
    typeof item.pickPreciseCoords,
    { accuracyMeters: string | null } | null
  > = true;
  const _gridPoint: Equal<typeof item.pickGridPoint, { y: number } | null> =
    true;
}
