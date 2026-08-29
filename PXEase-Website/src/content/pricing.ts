import { z } from "zod";

import { assertClaimReferencesExist, assertClaimsAllowedForRoute } from "./claims";
import { routeIdSchema } from "./route-ids";
import {
  claimIdSchema,
  faqIdSchema,
  nonEmptyStringSchema,
} from "./schema";

export const planIdSchema = z.enum(["trial", "personal", "pro", "business"]);
export type PlanId = z.infer<typeof planIdSchema>;

export const billingCadenceSchema = z.enum(["trial", "one-time", "month", "year"]);

const fallbackPriceSchema = z
  .object({
    key: nonEmptyStringSchema,
    amountMinor: z.number().int().nonnegative(),
    currency: z.literal("GBP"),
    displayAmount: nonEmptyStringSchema,
    cadence: billingCadenceSchema,
    cadenceLabel: nonEmptyStringSchema,
    qualifier: nonEmptyStringSchema,
  })
  .strict();

export const planRightSchema = z
  .object({
    key: nonEmptyStringSchema,
    label: nonEmptyStringSchema,
    detail: nonEmptyStringSchema,
    delivery: z.enum(["included", "planned", "not-included"]),
  })
  .strict();

export const pricingPlanSchema = z
  .object({
    id: planIdSchema,
    name: nonEmptyStringSchema,
    eyebrow: nonEmptyStringSchema,
    bestFor: nonEmptyStringSchema,
    summary: nonEmptyStringSchema,
    fallbackPrices: z.array(fallbackPriceSchema).min(1),
    rights: z.array(planRightSchema).min(1),
    claimIds: z.array(claimIdSchema).min(1),
    legalStatus: z.literal("owner-approved-pending-qualified-review"),
    checkoutEnabled: z.literal(false),
  })
  .strict();

export type PricingPlan = z.infer<typeof pricingPlanSchema>;
export type PricingPlanRight = z.infer<typeof planRightSchema>;

const CONSUMER_TAX_QUALIFIER =
  "UK consumer price includes applicable VAT. Paddle PricePreview supplies local currency, applicable tax and the checkout total.";
const BUSINESS_TAX_QUALIFIER =
  "Business tax treatment is pending catalogue and qualified legal review. Paddle PricePreview will show the applicable tax and checkout total.";

export const pricingPlans = z
  .object({
    trial: pricingPlanSchema,
    personal: pricingPlanSchema,
    pro: pricingPlanSchema,
    business: pricingPlanSchema,
  })
  .strict()
  .parse({
    trial: {
      id: "trial",
      name: "Trial",
      eyebrow: "Evaluate before paying",
      bestFor: "One person evaluating IPXEase on one Mac.",
      summary:
        "A free 14-day evaluation with no payment card. Time starts at the first successful licence activation, not account creation or download.",
      fallbackPrices: [
        {
          key: "trial",
          amountMinor: 0,
          currency: "GBP",
          displayAmount: "£0",
          cadence: "trial",
          cadenceLabel: "for 14 days, no card",
          qualifier: "No payment card is required.",
        },
      ],
      rights: [
        {
          key: "use",
          label: "Use",
          detail: "Evaluation by one verified person.",
          delivery: "included",
        },
        {
          key: "activations",
          label: "Active Macs",
          detail: "One active Mac.",
          delivery: "included",
        },
        {
          key: "start",
          label: "Trial start",
          detail: "The 14 days begin at first successful licence activation.",
          delivery: "included",
        },
        {
          key: "expiry",
          label: "After expiry",
          detail: "IPXEase stops licensed operations without deleting user-owned media or application data.",
          delivery: "included",
        },
      ],
      claimIds: ["claim-trial-launch-terms", "claim-user-media-preserved"],
      legalStatus: "owner-approved-pending-qualified-review",
      checkoutEnabled: false,
    },
    personal: {
      id: "personal",
      name: "Personal Perpetual",
      eyebrow: "For home labs",
      bestFor: "One person using IPXEase for personal, non-commercial work.",
      summary:
        "A perpetual right to the current major version, with 12 months of updates from purchase.",
      fallbackPrices: [
        {
          key: "personal-one-time",
          amountMinor: 9900,
          currency: "GBP",
          displayAmount: "£99",
          cadence: "one-time",
          cadenceLabel: "one time",
          qualifier: CONSUMER_TAX_QUALIFIER,
        },
      ],
      rights: [
        {
          key: "use",
          label: "Use",
          detail: "Personal and non-commercial use by one person.",
          delivery: "included",
        },
        {
          key: "activations",
          label: "Active Macs",
          detail: "Up to two active Macs.",
          delivery: "included",
        },
        {
          key: "version-right",
          label: "Version right",
          detail: "Perpetual use of the current major version.",
          delivery: "included",
        },
        {
          key: "updates",
          label: "Updates",
          detail: "Updates released during the first 12 months; later major upgrades may be paid.",
          delivery: "included",
        },
        {
          key: "commercial-use",
          label: "Commercial use",
          detail: "Not included.",
          delivery: "not-included",
        },
      ],
      claimIds: ["claim-personal-launch-terms"],
      legalStatus: "owner-approved-pending-qualified-review",
      checkoutEnabled: false,
    },
    pro: {
      id: "pro",
      name: "Pro",
      eyebrow: "For independent operators",
      bestFor: "One commercial operator working across up to five active Macs.",
      summary: "Commercial use with continuous upgrades while the subscription is active.",
      fallbackPrices: [
        {
          key: "pro-monthly",
          amountMinor: 1500,
          currency: "GBP",
          displayAmount: "£15",
          cadence: "month",
          cadenceLabel: "per month",
          qualifier: CONSUMER_TAX_QUALIFIER,
        },
        {
          key: "pro-annual",
          amountMinor: 15000,
          currency: "GBP",
          displayAmount: "£150",
          cadence: "year",
          cadenceLabel: "per year",
          qualifier: CONSUMER_TAX_QUALIFIER,
        },
      ],
      rights: [
        {
          key: "use",
          label: "Use",
          detail: "Commercial use by one person.",
          delivery: "included",
        },
        {
          key: "activations",
          label: "Active Macs",
          detail: "Up to five active Macs.",
          delivery: "included",
        },
        {
          key: "updates",
          label: "Updates",
          detail: "All updates while the subscription remains active.",
          delivery: "included",
        },
        {
          key: "support",
          label: "Support",
          detail: "Standard email support without a promised response time.",
          delivery: "included",
        },
      ],
      claimIds: ["claim-pro-launch-terms", "claim-support-service-level"],
      legalStatus: "owner-approved-pending-qualified-review",
      checkoutEnabled: false,
    },
    business: {
      id: "business",
      name: "Business",
      eyebrow: "For teams and managed environments",
      bestFor: "An organisation that needs shared ownership, procurement, or offline licensing.",
      summary:
        "The owner-approved base is five members and ten active Macs. Organisation features remain visibly planned until their commerce and account gates pass.",
      fallbackPrices: [
        {
          key: "business-annual-base",
          amountMinor: 74900,
          currency: "GBP",
          displayAmount: "from £749",
          cadence: "year",
          cadenceLabel: "per year",
          qualifier: BUSINESS_TAX_QUALIFIER,
        },
      ],
      rights: [
        {
          key: "use",
          label: "Use",
          detail: "Commercial use owned by one organisation.",
          delivery: "planned",
        },
        {
          key: "members",
          label: "Members",
          detail: "Five members in the base plan.",
          delivery: "planned",
        },
        {
          key: "activations",
          label: "Active Macs",
          detail: "Ten active Macs in the base plan.",
          delivery: "planned",
        },
        {
          key: "transfers",
          label: "Transfers",
          detail: "Audited, rate-limited activation transfers.",
          delivery: "planned",
        },
        {
          key: "procurement",
          label: "Procurement",
          detail: "Invoice and purchase-order path, subject to approved business terms.",
          delivery: "planned",
        },
        {
          key: "offline",
          label: "Offline licence",
          detail: "Optional signed offline licence-file workflow.",
          delivery: "planned",
        },
        {
          key: "support",
          label: "Support",
          detail: "Priority handling without a promised response time.",
          delivery: "planned",
        },
      ],
      claimIds: [
        "claim-business-launch-terms",
        "claim-business-organisation-controls",
        "claim-business-offline-licence",
        "claim-support-service-level",
      ],
      legalStatus: "owner-approved-pending-qualified-review",
      checkoutEnabled: false,
    },
  });

export const pricingPlanList = [
  pricingPlans.trial,
  pricingPlans.personal,
  pricingPlans.pro,
  pricingPlans.business,
] as const;

export const proAnnualComparison = z
  .object({
    method: z.literal("source-authored-owner-decision"),
    monthlyEquivalentAnnualAmountMinor: z.literal(18000),
    annualAmountMinor: z.literal(15000),
    savingAmountMinor: z.literal(3000),
    savingDisplay: z.literal("£30"),
    savingPercentBasisPoints: z.literal(1667),
    savingPercentDisplay: z.literal("16.7%"),
    statement: nonEmptyStringSchema,
  })
  .strict()
  .parse({
    method: "source-authored-owner-decision",
    monthlyEquivalentAnnualAmountMinor: 18000,
    annualAmountMinor: 15000,
    savingAmountMinor: 3000,
    savingDisplay: "£30",
    savingPercentBasisPoints: 1667,
    savingPercentDisplay: "16.7%",
    statement: "Pay annually and save £30, an explicit 16.7% against 12 monthly payments.",
  });

const paddleReferenceSchema = z
  .object({
    environment: z.enum(["sandbox", "live"]),
    productId: z.null(),
    productIdPlaceholder: nonEmptyStringSchema,
    priceId: z.null(),
    priceIdPlaceholder: nonEmptyStringSchema,
    catalogueStatus: z.literal("not-configured"),
  })
  .strict();

const paddleCatalogueItemSchema = z
  .object({
    key: z.enum(["personal-one-time", "pro-monthly", "pro-annual", "business-annual-base"]),
    planId: planIdSchema,
    references: z
      .object({
        sandbox: paddleReferenceSchema,
        live: paddleReferenceSchema,
      })
      .strict(),
  })
  .strict();

function emptyPaddleReference(
  environment: "sandbox" | "live",
  key: string,
): z.infer<typeof paddleReferenceSchema> {
  return {
    environment,
    productId: null,
    productIdPlaceholder: `PADDLE_${environment.toUpperCase()}_${key.toUpperCase().replaceAll("-", "_")}_PRODUCT_ID`,
    priceId: null,
    priceIdPlaceholder: `PADDLE_${environment.toUpperCase()}_${key.toUpperCase().replaceAll("-", "_")}_PRICE_ID`,
    catalogueStatus: "not-configured",
  };
}

const paddleCatalogueSource = [
  ["personal-one-time", "personal"],
  ["pro-monthly", "pro"],
  ["pro-annual", "pro"],
  ["business-annual-base", "business"],
] as const satisfies readonly (readonly [string, PlanId])[];

export const paddleCataloguePlaceholders = z.array(paddleCatalogueItemSchema).parse(
  paddleCatalogueSource.map(([key, planId]) => ({
    key,
    planId,
    references: {
      sandbox: emptyPaddleReference("sandbox", key),
      live: emptyPaddleReference("live", key),
    },
  })),
);

export const priceDisplayAuthority = z
  .object({
    fallbackPurpose: z.literal("pre-checkout GBP planning anchor"),
    liveAuthority: z.literal("Paddle PricePreview"),
    rule: nonEmptyStringSchema,
    taxArithmeticAllowedInBrowser: z.literal(false),
    taxCategory: z.null(),
    taxCategoryStatus: z.literal("pending-qualified-review"),
  })
  .strict()
  .parse({
    fallbackPurpose: "pre-checkout GBP planning anchor",
    liveAuthority: "Paddle PricePreview",
    rule: "Render Paddle's formatted local total and tax disclosure when available; never calculate tax or trust a browser-supplied amount.",
    taxArithmeticAllowedInBrowser: false,
    taxCategory: null,
    taxCategoryStatus: "pending-qualified-review",
  });

export const pricingComparisonRows = z
  .array(
    z
      .object({
        key: nonEmptyStringSchema,
        label: nonEmptyStringSchema,
        values: z.record(planIdSchema, nonEmptyStringSchema),
      })
      .strict(),
  )
  .parse([
    {
      key: "best-for",
      label: "Best for",
      values: {
        trial: "Evaluation",
        personal: "Personal, non-commercial use",
        pro: "One commercial operator",
        business: "Teams and managed environments (planned)",
      },
    },
    {
      key: "people",
      label: "People",
      values: {
        trial: "1 verified person",
        personal: "1 person",
        pro: "1 person",
        business: "5 members in the base plan (planned)",
      },
    },
    {
      key: "active-macs",
      label: "Active Macs",
      values: {
        trial: "1",
        personal: "2",
        pro: "5",
        business: "10 in the base plan (planned)",
      },
    },
    {
      key: "commercial-use",
      label: "Commercial use",
      values: {
        trial: "Evaluation only",
        personal: "Not included",
        pro: "Included",
        business: "Planned",
      },
    },
    {
      key: "updates",
      label: "Updates",
      values: {
        trial: "Current trial build",
        personal: "12 months; current major remains usable",
        pro: "While subscribed",
        business: "While subscribed (planned)",
      },
    },
    {
      key: "organisation",
      label: "Organisation ownership",
      values: {
        trial: "Not included",
        personal: "Not included",
        pro: "Not included",
        business: "Planned",
      },
    },
    {
      key: "offline-file",
      label: "Signed offline licence file",
      values: {
        trial: "Not included",
        personal: "Not included",
        pro: "Not included",
        business: "Optional and planned",
      },
    },
    {
      key: "activation-transfers",
      label: "Activation transfers",
      values: {
        trial: "Not specified",
        personal: "Not specified",
        pro: "Not specified",
        business: "Audited and rate-limited (planned)",
      },
    },
    {
      key: "support",
      label: "Support",
      values: {
        trial: "Not specified",
        personal: "Not specified",
        pro: "Standard email; no promised response time",
        business: "Priority handling planned; no promised response time",
      },
    },
    {
      key: "procurement",
      label: "Procurement",
      values: {
        trial: "Not included",
        personal: "Not included",
        pro: "Not included",
        business: "Invoice and purchase-order path (planned)",
      },
    },
  ]);

export const pricingDestinations = z
  .object({
    legal: z.array(routeIdSchema).min(1),
    account: z.array(routeIdSchema).min(1),
    help: z.array(routeIdSchema).min(1),
  })
  .strict()
  .parse({
    legal: ["legal-terms", "legal-eula", "legal-refunds", "legal-privacy"],
    account: ["account-billing", "account-organisation-billing"],
    help: ["support-licensing", "support-contact"],
  });

export const pricingPageCopy = z
  .object({
    eyebrow: nonEmptyStringSchema,
    headline: nonEmptyStringSchema,
    summary: nonEmptyStringSchema,
    availabilityNotice: nonEmptyStringSchema,
    comparisonHeading: nonEmptyStringSchema,
    termsHeading: nonEmptyStringSchema,
    planCtaLabels: z.record(planIdSchema, nonEmptyStringSchema),
    claimIds: z.array(claimIdSchema).min(1),
  })
  .strict()
  .parse({
    eyebrow: "Owner-approved launch pricing",
    headline: "Choose the rights that match how you work",
    summary:
      "Compare the no-card trial, Personal Perpetual, Pro and the planned Business offer. Every price remains subject to catalogue, legal and working-release gates.",
    availabilityNotice: "IPXEase is in prelaunch. Checkout and public download are not enabled.",
    comparisonHeading: "Compare every plan boundary",
    termsHeading: "Before you choose",
    planCtaLabels: {
      trial: "Join the trial list",
      personal: "Personal is not on sale yet",
      pro: "Pro is not on sale yet",
      business: "Ask about planned Business access",
    },
    claimIds: [
      "claim-release-prelaunch",
      "claim-live-checkout-available",
      "claim-trial-launch-terms",
      "claim-personal-launch-terms",
      "claim-pro-launch-terms",
      "claim-business-launch-terms",
    ],
  });

export const pricePreviewCopy = z
  .object({
    loading: nonEmptyStringSchema,
    success: nonEmptyStringSchema,
    fallback: nonEmptyStringSchema,
    unsupported: nonEmptyStringSchema,
    error: nonEmptyStringSchema,
    taxAuthority: nonEmptyStringSchema,
    retryLabel: nonEmptyStringSchema,
  })
  .strict()
  .parse({
    loading: "Checking the local price and applicable tax…",
    success: "Paddle supplied this local price and checkout total.",
    fallback:
      "A local preview is unavailable. The GBP amount is a planning anchor, and checkout remains disabled.",
    unsupported:
      "Paddle could not quote this plan for the selected location or currency. No amount will be estimated in the browser.",
    error:
      "The live price could not be checked. Try again later; no purchase or billing change has been made.",
    taxAuthority:
      "Paddle PricePreview is the authority for local currency, applicable tax and the checkout total.",
    retryLabel: "Check price again",
  });

export const pricingTermsCopy = z
  .array(
    z
      .object({
        key: z.enum([
          "trial",
          "perpetual",
          "tax",
          "cancellation",
          "refunds",
          "upgrades",
        ]),
        heading: nonEmptyStringSchema,
        body: nonEmptyStringSchema,
        status: z.enum(["owner-approved", "pending-qualified-review"]),
        claimIds: z.array(claimIdSchema).min(1),
        routeId: routeIdSchema,
      })
      .strict(),
  )
  .parse([
    {
      key: "trial",
      heading: "Trial timing",
      body: "The free 14-day trial needs no payment card and starts at first successful licence activation. Failed provisioning does not start the clock, and expiry does not delete user-owned media or application data.",
      status: "owner-approved",
      claimIds: ["claim-trial-launch-terms", "claim-user-media-preserved"],
      routeId: "support-licensing",
    },
    {
      key: "perpetual",
      heading: "Perpetual means the current major version",
      body: "Personal grants ongoing use of the current major version and 12 months of released updates. It is described only as a perpetual current-major right.",
      status: "pending-qualified-review",
      claimIds: ["claim-personal-launch-terms"],
      routeId: "legal-eula",
    },
    {
      key: "tax",
      heading: "Local price and tax",
      body: "GBP is the planning anchor. Paddle must supply the displayed local currency, applicable tax and checkout total; the browser never calculates tax.",
      status: "pending-qualified-review",
      claimIds: ["claim-live-checkout-available"],
      routeId: "legal-terms",
    },
    {
      key: "cancellation",
      heading: "Cancellation",
      body: "Subscription cancellation and the exact access end date require an authorised Paddle preview and approved terms before launch.",
      status: "pending-qualified-review",
      claimIds: ["claim-live-checkout-available"],
      routeId: "account-billing",
    },
    {
      key: "refunds",
      heading: "Refunds",
      body: "No refund promise is published until digital-content consent, Paddle responsibilities and entitlement effects receive qualified review.",
      status: "pending-qualified-review",
      claimIds: ["claim-live-checkout-available"],
      routeId: "legal-refunds",
    },
    {
      key: "upgrades",
      heading: "Plan changes and upgrades",
      body: "A future billing change must show Paddle's authoritative proration and total before confirmation. The browser cannot supply an amount or plan right.",
      status: "pending-qualified-review",
      claimIds: ["claim-live-checkout-available"],
      routeId: "account-billing",
    },
  ]);

export const businessPageCopy = z
  .object({
    eyebrow: nonEmptyStringSchema,
    headline: nonEmptyStringSchema,
    summary: nonEmptyStringSchema,
    valueHeading: nonEmptyStringSchema,
    values: z.array(nonEmptyStringSchema).min(1),
    procurementHeading: nonEmptyStringSchema,
    procurementBody: nonEmptyStringSchema,
    offlineHeading: nonEmptyStringSchema,
    offlineBody: nonEmptyStringSchema,
    ctaLabel: nonEmptyStringSchema,
    ctaUnavailableLabel: nonEmptyStringSchema,
    claimIds: z.array(claimIdSchema).min(1),
  })
  .strict()
  .parse({
    eyebrow: "Business plan direction",
    headline: "Organisation ownership without hidden authority",
    summary:
      "Business is planned for teams that need shared ownership, transferable activations, procurement and a reviewed offline option. It is not available to buy.",
    valueHeading: "The planned base",
    values: [
      "Five members and ten active Macs.",
      "Organisation-owned licensing and audited activation transfers.",
      "Invoice and purchase-order workflow.",
      "Optional signed offline licence file.",
      "Priority handling without a response-time promise.",
    ],
    procurementHeading: "Procurement needs reviewed terms",
    procurementBody:
      "Invoice, purchase-order, tax, buyer-role and renewal rules remain blocked until the Business catalogue and qualified legal review are complete.",
    offlineHeading: "Offline is a defined licence workflow, not an availability slogan",
    offlineBody:
      "The planned signed file needs explicit issuance, renewal, expiry, recovery and audit rules before an air-gapped claim can be published.",
    ctaLabel: "Ask about planned Business access",
    ctaUnavailableLabel: "Business sales are not open",
    claimIds: [
      "claim-business-launch-terms",
      "claim-business-organisation-controls",
      "claim-business-offline-licence",
      "claim-live-checkout-available",
      "claim-support-service-level",
    ],
  });

export const businessNarrative = z
  .object({
    headline: nonEmptyStringSchema,
    summary: nonEmptyStringSchema,
    boundaries: z.array(nonEmptyStringSchema).min(1),
    claimIds: z.array(claimIdSchema).min(1),
  })
  .strict()
  .parse({
    headline: "A planned organisation licence with explicit boundaries",
    summary:
      "Business is the owner-approved launch shape for teams that need shared ownership, managed activations, procurement, or signed offline licensing. It is not yet available to buy.",
    boundaries: [
      "The base plan is intended for five members and ten active Macs.",
      "Organisation controls and activation transfers remain planned until account and licensing gates pass.",
      "Invoice, purchase-order, tax, offline-file, and support terms need qualified review before sale.",
      "No response-time or uptime promise is published.",
    ],
    claimIds: [
      "claim-business-launch-terms",
      "claim-business-organisation-controls",
      "claim-business-offline-licence",
      "claim-live-checkout-available",
      "claim-support-service-level",
    ],
  });

export const businessFaq = z
  .array(
    z
      .object({
        id: faqIdSchema,
        question: nonEmptyStringSchema,
        answer: nonEmptyStringSchema,
        claimIds: z.array(claimIdSchema).min(1),
        linkRouteIds: z.array(routeIdSchema),
      })
      .strict(),
  )
  .parse([
    {
      id: "faq-business-buy-now",
      question: "Can my organisation buy IPXEase now?",
      answer:
        "No. IPXEase is in prelaunch, live checkout is disabled, and the Business account and licensing controls remain planned.",
      claimIds: [
        "claim-release-prelaunch",
        "claim-live-checkout-available",
        "claim-business-organisation-controls",
      ],
      linkRouteIds: ["download", "support-contact"],
    },
    {
      id: "faq-business-included",
      question: "What is the planned base configuration?",
      answer:
        "The owner-approved base is five members and ten active Macs from £749 per year. Transfer, procurement, offline licensing, tax and support terms need implementation and qualified review.",
      claimIds: [
        "claim-business-launch-terms",
        "claim-business-organisation-controls",
        "claim-business-offline-licence",
        "claim-support-service-level",
      ],
      linkRouteIds: ["pricing", "legal-terms"],
    },
    {
      id: "faq-business-offline",
      question: "Does Business work in an air-gapped environment?",
      answer:
        "A signed offline licence-file option is planned. Its issuance, renewal, expiry and recovery policy is not approved yet, so the site does not promise current air-gapped availability.",
      claimIds: ["claim-business-offline-licence"],
      linkRouteIds: ["support-licensing", "security"],
    },
    {
      id: "faq-business-support",
      question: "What does priority support include?",
      answer:
        "No service level is published. Priority handling is an owner-approved plan direction whose response targets and exclusions need operational and legal approval.",
      claimIds: ["claim-support-service-level"],
      linkRouteIds: ["support-contact", "legal-terms"],
    },
  ]);

export function getPricingPlan(planId: PlanId): PricingPlan {
  return pricingPlans[planId];
}

export function getPublishablePlanRights(planId: PlanId): PricingPlanRight[] {
  return pricingPlans[planId].rights.filter((right) => right.delivery === "included");
}

export const pricingOfferViewSchema = z.enum([
  "home-summary",
  "pricing-full",
  "business-summary",
]);
export type PricingOfferView = z.infer<typeof pricingOfferViewSchema>;

export const pricingOfferSummarySchema = z
  .object({
    id: planIdSchema,
    name: nonEmptyStringSchema,
    bestFor: nonEmptyStringSchema,
    summary: nonEmptyStringSchema,
    displayPrice: nonEmptyStringSchema,
    cadenceLabel: nonEmptyStringSchema,
    checkoutEnabled: z.literal(false),
    claimIds: z.array(claimIdSchema).min(1),
  })
  .strict();

export type PricingOfferSummary = z.infer<typeof pricingOfferSummarySchema>;

export const homePricingOffers = z.array(pricingOfferSummarySchema).parse([
  {
    id: "trial",
    name: "Trial",
    bestFor: "One person evaluating on one active Mac.",
    summary: "Fourteen days with no payment card, starting at first successful activation.",
    displayPrice: "£0",
    cadenceLabel: "for 14 days, no card",
    checkoutEnabled: false,
    claimIds: ["claim-trial-launch-terms"],
  },
  {
    id: "personal",
    name: "Personal Perpetual",
    bestFor: "One person's personal, non-commercial work.",
    summary: "A current-major perpetual right for two active Macs, with 12 months of updates.",
    displayPrice: "£99",
    cadenceLabel: "one time",
    checkoutEnabled: false,
    claimIds: ["claim-personal-launch-terms"],
  },
  {
    id: "pro",
    name: "Pro",
    bestFor: "One commercial operator working across up to five active Macs.",
    summary: "Choose the owner-approved monthly or annual subscription direction.",
    displayPrice: "£15 monthly or £150 annually",
    cadenceLabel: "subscription",
    checkoutEnabled: false,
    claimIds: ["claim-pro-launch-terms"],
  },
  {
    id: "business",
    name: "Business",
    bestFor: "A team evaluating the planned five-member, ten-Mac base.",
    summary: "The owner-approved Business launch direction starts with five members and ten active Macs.",
    displayPrice: "from £749",
    cadenceLabel: "per year",
    checkoutEnabled: false,
    claimIds: ["claim-business-launch-terms"],
  },
]);

export function getPricingOffers(view: "home-summary"): readonly PricingOfferSummary[];
export function getPricingOffers(view: "pricing-full"): readonly PricingPlan[];
export function getPricingOffers(view: "business-summary"): readonly PricingOfferSummary[];
export function getPricingOffers(
  view: PricingOfferView,
): readonly PricingOfferSummary[] | readonly PricingPlan[] {
  if (view === "home-summary") return homePricingOffers;
  if (view === "business-summary") {
    return homePricingOffers.filter((offer) => offer.id === "business");
  }
  return pricingPlanList;
}

for (const plan of pricingPlanList) {
  if (plan.id !== planIdSchema.parse(plan.id)) {
    throw new Error(`Pricing plan key mismatch for ${plan.id}`);
  }
  assertClaimReferencesExist(plan.claimIds);
  assertClaimsAllowedForRoute(plan.claimIds, "pricing");
}
assertClaimReferencesExist(businessNarrative.claimIds);
assertClaimsAllowedForRoute(businessNarrative.claimIds, "business");
for (const item of businessFaq) {
  assertClaimReferencesExist(item.claimIds);
  assertClaimsAllowedForRoute(item.claimIds, "business");
}
assertClaimReferencesExist(pricingPageCopy.claimIds);
assertClaimsAllowedForRoute(pricingPageCopy.claimIds, "pricing");
for (const item of pricingTermsCopy) {
  assertClaimReferencesExist(item.claimIds);
  assertClaimsAllowedForRoute(item.claimIds, "pricing");
}
assertClaimReferencesExist(businessPageCopy.claimIds);
assertClaimsAllowedForRoute(businessPageCopy.claimIds, "business");
for (const offer of homePricingOffers) {
  assertClaimReferencesExist(offer.claimIds);
  assertClaimsAllowedForRoute(offer.claimIds, "home");
}
