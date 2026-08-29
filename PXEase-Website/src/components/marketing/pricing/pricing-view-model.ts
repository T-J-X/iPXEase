export const PLAN_IDS = ["trial", "personal", "pro", "business"] as const;

export type PlanId = (typeof PLAN_IDS)[number];
export type BillingTerm = "monthly" | "annual";
export type PriceKey =
  "trial" | "personal" | "pro-monthly" | "pro-annual" | "business";

export type PricingProjectionState =
  "authoritative" | "fallback" | "unsupported-locale" | "error";

export interface PriceQuote {
  formattedTotal: string;
  cadence: string;
  qualifier?: string;
  taxDisclosure: string;
}

/**
 * UI-safe projection expected from W16's GetPublicPricing boundary.
 *
 * It deliberately excludes amounts in minor units, Paddle IDs, customer IDs,
 * and ownership IDs. W16 validates vendor data before it reaches this shape.
 */
export interface PublicPricingProjection {
  state: PricingProjectionState;
  locale?: string;
  checkoutMode: "enabled" | "disabled";
  prices?: Partial<Record<PriceKey, PriceQuote>>;
}

export interface PreviewMessage {
  label: string;
  message: string;
  announcement: string;
}

export interface PlanEntitlement {
  label: string;
  value: string;
}

export type PlanAction =
  | {
      kind: "link";
      href: string;
      label: string;
      supportingText?: string;
    }
  | {
      kind: "checkout";
      label: string;
      offerKey: "personal" | "pro";
      supportingText?: string;
    }
  | {
      kind: "disabled";
      label: string;
      reason: string;
    };

export interface PlanContent {
  id: PlanId;
  routeLabel: string;
  name: string;
  bestFor: string;
  description: string;
  entitlements: readonly PlanEntitlement[];
  action: PlanAction;
}

export interface ComparisonCell {
  value: string;
  detail?: string;
}

export interface ComparisonRow {
  id: string;
  label: string;
  values: Readonly<Record<PlanId, ComparisonCell>>;
}

export interface CommercialTerm {
  id: string;
  title: string;
  description: string;
  statusLabel?: string;
  href?: string;
  linkLabel?: string;
}

export interface PricingPageContent {
  metadata: {
    title: string | { absolute: string };
    description: string;
    alternates?: { canonical: string };
    robots?: { index: boolean; follow: boolean };
    openGraph?: {
      title: string;
      description: string;
      type: "website";
    };
  };
  eyebrow: string;
  title: string;
  introduction: string;
  termSelector: {
    legend: string;
    monthlyLabel: string;
    annualLabel: string;
    submitLabel: string;
  };
  annualComparison: {
    label: string;
    detail: string;
  };
  previewMessages: Readonly<
    Record<PricingProjectionState | "loading", PreviewMessage>
  >;
  fallbackPrices: Readonly<Record<PriceKey, PriceQuote>>;
  fallbackTaxDisclosure: string;
  priceSourceLabels: Readonly<Record<"paddle" | "catalogue", string>>;
  plans: readonly PlanContent[];
  comparison: {
    title: string;
    introduction: string;
    caption: string;
    rows: readonly ComparisonRow[];
  };
  terms: {
    title: string;
    introduction: string;
    items: readonly CommercialTerm[];
  };
  faq: CommercialFaqContent;
  commerceMode: "enabled" | "disabled";
  commerceUnavailableReason: string;
}

export interface BusinessValue {
  id: string;
  label: string;
  title: string;
  description?: string;
}

export interface ProcurementStep {
  id: string;
  label: string;
  title: string;
  description: string;
}

export interface BusinessFaqItem {
  id: string;
  question: string;
  answer: string;
  href?: string;
  linkLabel?: string;
}

export interface CommercialFaqContent {
  title: string;
  introduction: string;
  items: readonly BusinessFaqItem[];
}

export interface BusinessPageContent {
  metadata: {
    title: string | { absolute: string };
    description: string;
    alternates?: { canonical: string };
    robots?: { index: boolean; follow: boolean };
    openGraph?: {
      title: string;
      description: string;
      type: "website";
    };
  };
  eyebrow: string;
  title: string;
  introduction: string;
  priceContext: string;
  values: {
    title: string;
    introduction: string;
    items: readonly BusinessValue[];
  };
  controlLedger: {
    title: string;
    introduction: string;
    rows: readonly PlanEntitlement[];
  };
  procurement: {
    title: string;
    introduction: string;
    steps: readonly ProcurementStep[];
  };
  offline: {
    title: string;
    description: string;
    limitation: string;
  };
  faq: CommercialFaqContent;
  cta: {
    title: string;
    description: string;
    href: string;
    label: string;
    supportingText: string;
  };
}

export interface DisplayPrice extends PriceQuote {
  source: "paddle" | "catalogue";
}

export type ResolvedPlanAction =
  | Extract<PlanAction, { kind: "link" | "disabled" }>
  | {
      kind: "checkout";
      label: string;
      offerKey: "personal" | "pro";
      billingTerm: BillingTerm | "one_time";
      supportingText?: string;
    };

export interface PlanViewModel extends Omit<PlanContent, "action"> {
  price: DisplayPrice;
  action: ResolvedPlanAction;
}

export interface PricingPageViewModel {
  content: PricingPageContent;
  billingTerm: BillingTerm;
  preview: PreviewMessage & {
    state: PricingProjectionState;
    locale?: string;
    taxDisclosure: string;
  };
  prices: Readonly<Record<PriceKey, DisplayPrice>>;
  plans: readonly PlanViewModel[];
}

const paidPriceKeys = [
  "personal",
  "pro-monthly",
  "pro-annual",
  "business",
] as const satisfies readonly PriceKey[];

type PaidPriceKey = (typeof paidPriceKeys)[number];

export function parseBillingTerm(
  value: string | readonly string[] | undefined,
): BillingTerm {
  const candidate = Array.isArray(value) ? value[0] : value;
  return candidate === "monthly" ? "monthly" : "annual";
}

export function selectedPriceKey(
  planId: PlanId,
  billingTerm: BillingTerm,
): PriceKey {
  if (planId === "pro") {
    return billingTerm === "monthly" ? "pro-monthly" : "pro-annual";
  }

  return planId;
}

function hasCompleteAuthoritativePrices(
  projection: PublicPricingProjection,
): projection is PublicPricingProjection & {
  state: "authoritative";
  prices: Record<PaidPriceKey, PriceQuote>;
} {
  if (projection.state !== "authoritative" || !projection.prices) {
    return false;
  }

  return paidPriceKeys.every((key) => {
    const quote = projection.prices?.[key];
    return Boolean(
      quote?.formattedTotal.trim() &&
      quote.cadence.trim() &&
      quote.taxDisclosure.trim(),
    );
  });
}

function resolvePrices(
  content: PricingPageContent,
  projection: PublicPricingProjection,
): {
  prices: Readonly<Record<PriceKey, DisplayPrice>>;
  state: PricingProjectionState;
} {
  if (!hasCompleteAuthoritativePrices(projection)) {
    return {
      state: projection.state === "authoritative" ? "error" : projection.state,
      prices: {
        trial: { ...content.fallbackPrices.trial, source: "catalogue" },
        personal: { ...content.fallbackPrices.personal, source: "catalogue" },
        "pro-monthly": {
          ...content.fallbackPrices["pro-monthly"],
          source: "catalogue",
        },
        "pro-annual": {
          ...content.fallbackPrices["pro-annual"],
          source: "catalogue",
        },
        business: { ...content.fallbackPrices.business, source: "catalogue" },
      },
    };
  }

  return {
    state: "authoritative",
    prices: {
      trial: { ...content.fallbackPrices.trial, source: "catalogue" },
      personal: { ...projection.prices.personal, source: "paddle" },
      "pro-monthly": {
        ...projection.prices["pro-monthly"],
        source: "paddle",
      },
      "pro-annual": {
        ...projection.prices["pro-annual"],
        source: "paddle",
      },
      business: { ...projection.prices.business, source: "paddle" },
    },
  };
}

function resolveAction(
  action: PlanAction,
  content: PricingPageContent,
  projection: PublicPricingProjection,
  billingTerm: BillingTerm,
): ResolvedPlanAction {
  if (action.kind !== "checkout") {
    return action;
  }

  if (
    content.commerceMode !== "enabled" ||
    projection.checkoutMode !== "enabled"
  ) {
    return {
      kind: "disabled",
      label: action.label,
      reason: content.commerceUnavailableReason,
    };
  }

  return {
    ...action,
    billingTerm: action.offerKey === "pro" ? billingTerm : "one_time",
  };
}

export function buildPricingPageViewModel(
  content: PricingPageContent,
  projection: PublicPricingProjection,
  billingTerm: BillingTerm,
): PricingPageViewModel {
  const { prices, state } = resolvePrices(content, projection);
  const previewMessage = content.previewMessages[state];

  return {
    content,
    billingTerm,
    prices,
    preview: {
      ...previewMessage,
      state,
      ...(state === "authoritative" && projection.locale
        ? { locale: projection.locale }
        : {}),
      taxDisclosure:
        state === "authoritative"
          ? paidPriceKeys
              .map((key) => prices[key].taxDisclosure)
              .filter((value, index, values) => values.indexOf(value) === index)
              .join(" ")
          : content.fallbackTaxDisclosure,
    },
    plans: content.plans.map((plan) => ({
      ...plan,
      price: prices[selectedPriceKey(plan.id, billingTerm)],
      action: resolveAction(plan.action, content, projection, billingTerm),
    })),
  };
}
