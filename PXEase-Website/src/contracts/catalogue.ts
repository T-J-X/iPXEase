import type { CurrencyCode, DeploymentEnvironment, IsoDateTime, MoneyMinor } from "./shared";

export const CATALOGUE_PLAN_KEYS = ["trial", "personal", "pro", "business"] as const;
export type CataloguePlanKey = (typeof CATALOGUE_PLAN_KEYS)[number];

export const BILLING_CADENCES = ["none", "month", "year"] as const;
export type BillingCadence = (typeof BILLING_CADENCES)[number];

export interface CataloguePriceDto {
  readonly priceKey: string;
  readonly plan: CataloguePlanKey;
  readonly cadence: BillingCadence;
  readonly amountMinor: MoneyMinor;
  readonly currency: CurrencyCode;
  readonly taxPresentation: "inclusive" | "exclusive" | "not_applicable";
  readonly environment: DeploymentEnvironment;
  readonly effectiveFrom: IsoDateTime;
  readonly effectiveUntil?: IsoDateTime;
}

export interface CatalogueProductDto {
  readonly productKey: string;
  readonly plan: CataloguePlanKey;
  readonly name: string;
  readonly audience: "individual" | "organisation";
  readonly includedMembers: number;
  readonly includedActivations: number;
  readonly prices: readonly CataloguePriceDto[];
  readonly catalogueVersion: bigint;
}

export interface GetCatalogueQuery {
  readonly currency?: CurrencyCode;
  readonly locale?: string;
}

export interface CatalogueDto {
  readonly products: readonly CatalogueProductDto[];
  readonly version: bigint;
  readonly generatedAt: IsoDateTime;
}

export interface PricePreviewRequest {
  readonly priceKey: string;
  readonly quantity: number;
  readonly countryCode?: string;
  readonly postalCode?: string;
}

export interface PricePreviewDto {
  readonly subtotalMinor: MoneyMinor;
  readonly taxMinor: MoneyMinor;
  readonly totalMinor: MoneyMinor;
  readonly currency: CurrencyCode;
  readonly taxInclusive: boolean;
  readonly expiresAt: IsoDateTime;
}
