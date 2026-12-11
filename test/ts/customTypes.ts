// SPDX-FileCopyrightText: 2025 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs.contributors>
//
// SPDX-License-Identifier: MIT

export type ColorPalette = {
  primary: string;
  secondary: string;
  accent: string;
};

export type ColorPaletteValidationErrors = {
  primary?: string[];
  secondary?: string[];
  accent?: string[];
};

export type GeoPoint = {
  lat: number;
  lng: number;
};

export type GeoPointValidationErrors = {
  lat?: string[];
  lng?: string[];
};

// The bare wire shape: typescript_field_names/0 doesn't apply to bare values.
export type Palette = { primary: string; accent?: string | null };

// The bare wire shape: map-storage keys formatted by the output formatter,
// undeclared keys included.
export type Coordinates = {
  lat: number;
  lng: number;
  recordedOn?: string | null;
  recordedAt?: string | null;
  source?: string | null;
  accuracy?: string | null;
  internal?: string;
};

export type CompositePoint = { x: number; y: number };

// The bare wire shape of AshTypescript.Test.PositiveMoney, a NewType over
// Money: Money's, `format_options` included.
export type PositiveMoney = {
  currency: string;
  amount: string;
  format_options: unknown[];
};

export type Percentage = number;

export type PercentageValidationErrors = string[];

export type PriorityScore = number;

export type PriorityScoreValidationErrors = string[];

// Custom error handler for RPC responses
export function handleRpcResponseError(response: Response) {
  return {
    success: false as const,
    errors: [
      {
        type: "network" as const,
        message: `HTTP ${response.status}: ${response.statusText}`,
        details: {}
      }
    ]
  };
}
