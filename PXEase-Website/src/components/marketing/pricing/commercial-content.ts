import {
  businessFaq,
  businessNarrative,
  businessPageCopy,
  priceDisplayAuthority,
  pricePreviewCopy,
  pricingComparisonRows,
  pricingPageCopy,
  pricingPlans,
  pricingTermsCopy,
  proAnnualComparison,
} from "@/content/pricing";
import { listFaqsForRoute } from "@/content/faq";
import { currentReleaseState, releaseCtas } from "@/content/releases";
import { getRoute, resolveRoutePath } from "@/content/routes";
import { getRouteMetadata } from "@/content/seo";

import type {
  BusinessPageContent,
  ComparisonRow,
  PlanContent,
  PlanEntitlement,
  PlanId,
  PriceKey,
  PriceQuote,
  PricingPageContent,
} from "./pricing-view-model";

type SourcePlan = (typeof pricingPlans)[PlanId];
type SourceFallbackPrice = SourcePlan["fallbackPrices"][number];

function requireFallbackPrice(
  plan: SourcePlan,
  key: string,
): SourceFallbackPrice {
  const price = plan.fallbackPrices.find((candidate) => candidate.key === key);

  if (!price) {
    throw new Error(`Missing W03 fallback price ${key}`);
  }

  return price;
}

function toPriceQuote(price: SourceFallbackPrice): PriceQuote {
  const fromPrefix = "from ";

  if (price.displayAmount.toLocaleLowerCase("en-GB").startsWith(fromPrefix)) {
    return {
      cadence: price.cadenceLabel,
      formattedTotal: price.displayAmount.slice(fromPrefix.length),
      qualifier: price.displayAmount.slice(0, fromPrefix.length).trimEnd(),
      taxDisclosure: price.qualifier,
    };
  }

  return {
    cadence: price.cadenceLabel,
    formattedTotal: price.displayAmount,
    taxDisclosure: price.qualifier,
  };
}

function publishableRightValue(right: SourcePlan["rights"][number]): string {
  if (right.delivery === "planned") {
    return `Planned — ${right.detail}`;
  }

  if (
    right.delivery === "not-included" &&
    !right.detail.toLocaleLowerCase("en-GB").startsWith("not included")
  ) {
    return `Not included — ${right.detail}`;
  }

  return right.detail;
}

function toEntitlements(plan: SourcePlan): readonly PlanEntitlement[] {
  return plan.rights.map((right) => ({
    label: right.label,
    value: publishableRightValue(right),
  }));
}

function planAction(planId: PlanId): PlanContent["action"] {
  if (planId === "trial") {
    const releaseCta = releaseCtas[currentReleaseState.state];

    return {
      kind: "link",
      href: resolveRoutePath(releaseCta.routeId),
      label: pricingPageCopy.planCtaLabels.trial,
      supportingText: releaseCta.description,
    };
  }

  if (planId === "business") {
    return {
      kind: "link",
      href: resolveRoutePath("support-contact"),
      label: pricingPageCopy.planCtaLabels.business,
      supportingText: businessPageCopy.ctaUnavailableLabel,
    };
  }

  return {
    kind: "checkout",
    label: pricingPageCopy.planCtaLabels[planId],
    offerKey: planId,
    supportingText: pricingPageCopy.availabilityNotice,
  };
}

function toPlanContent(plan: SourcePlan): PlanContent {
  return {
    action: planAction(plan.id),
    bestFor: plan.bestFor,
    description: plan.summary,
    entitlements: toEntitlements(plan),
    id: plan.id,
    name: plan.name,
    routeLabel: plan.eyebrow,
  };
}

function sourceComparisonRows(): readonly ComparisonRow[] {
  return pricingComparisonRows.map((row) => ({
    id: row.key,
    label: row.label,
    values: {
      business: { value: row.values.business },
      personal: { value: row.values.personal },
      pro: { value: row.values.pro },
      trial: { value: row.values.trial },
    },
  }));
}

function rightValue(
  plan: SourcePlan,
  key: string,
  unavailable = "Not included",
): string {
  const right = plan.rights.find((candidate) => candidate.key === key);

  return right ? publishableRightValue(right) : unavailable;
}

const operationalComparisonRows: readonly ComparisonRow[] = [
  {
    id: "activation-transfers",
    label: "Managed activation transfers",
    values: {
      trial: { value: "Not included" },
      personal: { value: "Not included" },
      pro: { value: "Not included" },
      business: { value: rightValue(pricingPlans.business, "transfers") },
    },
  },
  {
    id: "support",
    label: "Support",
    values: {
      trial: {
        value: rightValue(pricingPlans.trial, "support", "Not specified"),
      },
      personal: {
        value: rightValue(pricingPlans.personal, "support", "Not specified"),
      },
      pro: { value: rightValue(pricingPlans.pro, "support") },
      business: { value: rightValue(pricingPlans.business, "support") },
    },
  },
  {
    id: "procurement",
    label: "Invoice and purchase-order path",
    values: {
      trial: { value: "Not included" },
      personal: { value: "Not included" },
      pro: { value: "Not included" },
      business: { value: rightValue(pricingPlans.business, "procurement") },
    },
  },
];

const fallbackPriceSources: Readonly<Record<PriceKey, SourceFallbackPrice>> = {
  trial: requireFallbackPrice(pricingPlans.trial, "trial"),
  personal: requireFallbackPrice(pricingPlans.personal, "personal-one-time"),
  "pro-monthly": requireFallbackPrice(pricingPlans.pro, "pro-monthly"),
  "pro-annual": requireFallbackPrice(pricingPlans.pro, "pro-annual"),
  business: requireFallbackPrice(pricingPlans.business, "business-annual-base"),
};

const checkoutEnabled =
  pricingPlans.personal.checkoutEnabled && pricingPlans.pro.checkoutEnabled;

function pageMetadata(routeId: "pricing" | "business") {
  const source = getRouteMetadata(routeId);

  return {
    title: { absolute: source.title },
    description: source.description,
    ...(source.canonical
      ? { alternates: { canonical: source.canonical } }
      : {}),
    robots: source.robots,
    openGraph: {
      title: source.openGraph.title,
      description: source.openGraph.description,
      type: "website" as const,
    },
  };
}

export const pricingPageContent: PricingPageContent = {
  metadata: pageMetadata("pricing"),
  eyebrow: pricingPageCopy.eyebrow,
  title: pricingPageCopy.headline,
  introduction: pricingPageCopy.summary,
  termSelector: {
    legend: "Show Pro price",
    monthlyLabel: "Monthly",
    annualLabel: "Annual",
    submitLabel: "Update prices",
  },
  annualComparison: {
    label: `Save ${proAnnualComparison.savingDisplay} (${proAnnualComparison.savingPercentDisplay})`,
    detail: proAnnualComparison.statement,
  },
  previewMessages: {
    loading: {
      label: "Checking local price",
      message: pricePreviewCopy.loading,
      announcement: pricePreviewCopy.loading,
    },
    authoritative: {
      label: "Local price preview",
      message: pricePreviewCopy.success,
      announcement: pricePreviewCopy.success,
    },
    fallback: {
      label: "Catalogue projection",
      message: pricePreviewCopy.fallback,
      announcement: pricePreviewCopy.fallback,
    },
    "unsupported-locale": {
      label: "Locale not supported",
      message: pricePreviewCopy.unsupported,
      announcement: pricePreviewCopy.unsupported,
    },
    error: {
      label: "Price preview unavailable",
      message: pricePreviewCopy.error,
      announcement: pricePreviewCopy.error,
    },
  },
  fallbackPrices: {
    trial: toPriceQuote(fallbackPriceSources.trial),
    personal: toPriceQuote(fallbackPriceSources.personal),
    "pro-monthly": toPriceQuote(fallbackPriceSources["pro-monthly"]),
    "pro-annual": toPriceQuote(fallbackPriceSources["pro-annual"]),
    business: toPriceQuote(fallbackPriceSources.business),
  },
  fallbackTaxDisclosure: `${pricePreviewCopy.fallback} ${pricePreviewCopy.taxAuthority}`,
  priceSourceLabels: {
    paddle: priceDisplayAuthority.liveAuthority,
    catalogue: priceDisplayAuthority.fallbackPurpose,
  },
  plans: [
    toPlanContent(pricingPlans.trial),
    toPlanContent(pricingPlans.personal),
    toPlanContent(pricingPlans.pro),
    toPlanContent(pricingPlans.business),
  ],
  comparison: {
    title: pricingPageCopy.comparisonHeading,
    introduction:
      "Compare ownership, active Macs, commercial rights, updates, organisation controls, offline use, support, and procurement.",
    caption: "Trial, Personal Perpetual, Pro, and planned Business rights.",
    rows: [...sourceComparisonRows(), ...operationalComparisonRows],
  },
  terms: {
    title: pricingPageCopy.termsHeading,
    introduction: pricingPageCopy.availabilityNotice,
    items: pricingTermsCopy.map((term) => ({
      id: term.key,
      title: term.heading,
      description: term.body,
      statusLabel:
        term.status === "owner-approved"
          ? "Owner-approved direction"
          : "Pending qualified review",
      href: resolveRoutePath(term.routeId),
      linkLabel: `Open ${getRoute(term.routeId).label}`,
    })),
  },
  faq: {
    title: "Pricing questions",
    introduction: pricingPageCopy.summary,
    items: listFaqsForRoute("pricing").map((item) => {
      const routeId = item.routes.find((candidate) => candidate !== "pricing");

      return {
        id: item.id,
        question: item.question,
        answer: item.answer,
        ...(routeId
          ? {
              href: resolveRoutePath(routeId),
              linkLabel: `Open ${getRoute(routeId).label}`,
            }
          : {}),
      };
    }),
  },
  commerceMode: checkoutEnabled ? "enabled" : "disabled",
  commerceUnavailableReason: pricingPageCopy.availabilityNotice,
};

export const businessPageContent: BusinessPageContent = {
  metadata: pageMetadata("business"),
  eyebrow: businessPageCopy.eyebrow,
  title: businessPageCopy.headline,
  introduction: businessPageCopy.summary,
  priceContext: pricingPlans.business.summary,
  values: {
    title: businessPageCopy.valueHeading,
    introduction: businessNarrative.summary,
    items: businessPageCopy.values.map((value, index) => ({
      id: `business-value-${index + 1}`,
      label: String(index + 1).padStart(2, "0"),
      title: value,
    })),
  },
  controlLedger: {
    title: businessNarrative.headline,
    introduction: businessNarrative.summary,
    rows: toEntitlements(pricingPlans.business),
  },
  procurement: {
    title: businessPageCopy.procurementHeading,
    introduction: businessPageCopy.procurementBody,
    steps: [
      {
        id: "reviewed-terms",
        label: "Gate",
        title: businessPageCopy.ctaUnavailableLabel,
        description: businessPageCopy.procurementBody,
      },
    ],
  },
  offline: {
    title: businessPageCopy.offlineHeading,
    description: businessPageCopy.offlineBody,
    limitation: businessNarrative.boundaries.join(" "),
  },
  faq: {
    title: "Business questions",
    introduction: businessPageCopy.summary,
    items: businessFaq.map((item) => {
      const routeId = item.linkRouteIds[0];

      return {
        id: item.id,
        question: item.question,
        answer: item.answer,
        ...(routeId
          ? {
              href: resolveRoutePath(routeId),
              linkLabel: `Open ${getRoute(routeId).label}`,
            }
          : {}),
      };
    }),
  },
  cta: {
    title: businessNarrative.headline,
    description: businessNarrative.summary,
    href: resolveRoutePath("support-contact"),
    label: businessPageCopy.ctaLabel,
    supportingText: businessPageCopy.ctaUnavailableLabel,
  },
};
