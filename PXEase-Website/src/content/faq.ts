import { z } from "zod";

import { assertClaimReferencesExist, assertClaimsAllowedForRoute } from "./claims";
import { businessFaq } from "./pricing";
import { productFaq } from "./product";
import { routeIdSchema, type RouteId } from "./route-ids";
import {
  claimIdSchema,
  faqIdSchema,
  nonEmptyStringSchema,
} from "./schema";
import { supportFaq } from "./support";

export const faqRecordSchema = z
  .object({
    id: faqIdSchema,
    category: z.enum(["product", "pricing", "business", "release", "support"]),
    question: nonEmptyStringSchema,
    answer: nonEmptyStringSchema,
    claimIds: z.array(claimIdSchema).min(1),
    routes: z.array(routeIdSchema).min(1),
    structuredDataEligible: z.literal(false),
  })
  .strict();

export type FaqRecord = z.infer<typeof faqRecordSchema>;

const additionalFaqRecords = [
  {
    id: "faq-pricing-trial-start",
    category: "pricing",
    question: "When does the 14-day trial start?",
    answer:
      "It starts at first successful licence activation, not account creation or download. No payment card is required.",
    claimIds: ["claim-trial-launch-terms"],
    routes: ["pricing", "support-licensing"],
    structuredDataEligible: false,
  },
  {
    id: "faq-pricing-perpetual",
    category: "pricing",
    question: "What does Personal Perpetual include?",
    answer:
      "It is the owner-approved current-major right for one person's non-commercial use on two active Macs, with 12 months of updates. Final licence wording needs qualified review.",
    claimIds: ["claim-personal-launch-terms"],
    routes: ["pricing", "support-licensing"],
    structuredDataEligible: false,
  },
  {
    id: "faq-pricing-pro-annual",
    category: "pricing",
    question: "How does Pro annual compare with monthly?",
    answer:
      "The owner-approved annual price is £150. That saves £30, or 16.7%, against 12 payments of £15.",
    claimIds: ["claim-pro-launch-terms"],
    routes: ["pricing"],
    structuredDataEligible: false,
  },
  {
    id: "faq-pricing-tax",
    category: "pricing",
    question: "Does the displayed price include tax?",
    answer:
      "GBP is the planning anchor. At launch, Paddle PricePreview must provide local currency, applicable tax and the checkout total. Checkout is not live yet.",
    claimIds: ["claim-live-checkout-available"],
    routes: ["pricing", "business"],
    structuredDataEligible: false,
  },
  {
    id: "faq-release-current",
    category: "release",
    question: "Is IPXEase available now?",
    answer:
      "No. IPXEase is in prelaunch, with no approved signed and notarised public artifact.",
    claimIds: [
      "claim-release-prelaunch",
      "claim-public-download-available",
      "claim-signed-notarised-public-release",
    ],
    routes: ["home", "download", "release-notes", "support"],
    structuredDataEligible: false,
  },
] as const;

export const faqRecords = z.array(faqRecordSchema).parse([
  ...productFaq.map((item) => ({
    id: item.id,
    category: "product",
    question: item.question,
    answer: item.answer,
    claimIds: item.claimIds,
    routes: ["product"],
    structuredDataEligible: false,
  })),
  ...businessFaq.map((item) => ({
    id: item.id,
    category: "business",
    question: item.question,
    answer: item.answer,
    claimIds: item.claimIds,
    routes: ["business"],
    structuredDataEligible: false,
  })),
  ...supportFaq.map((item) => ({
    id: item.id,
    category: "support",
    question: item.question,
    answer: item.answer,
    claimIds: item.claimIds,
    routes: ["support"],
    structuredDataEligible: false,
  })),
  ...additionalFaqRecords,
]);

export const faqStructuredDataPolicy = z
  .object({
    enabled: z.literal(false),
    reviewedAt: z.literal("2026-08-29"),
    authority: z.literal("Google Search Central FAQ structured data guidance"),
    reason: nonEmptyStringSchema,
  })
  .strict()
  .parse({
    enabled: false,
    reviewedAt: "2026-08-29",
    authority: "Google Search Central FAQ structured data guidance",
    reason:
      "FAQ rich results are limited to well-known authoritative government and health sites. IPXEase does not qualify, so visible FAQs publish without FAQPage markup.",
  });

export function listFaqsForRoute(routeId: RouteId): FaqRecord[] {
  return faqRecords.filter((record) => record.routes.includes(routeId));
}

for (const record of faqRecords) {
  assertClaimReferencesExist(record.claimIds);
  for (const routeId of record.routes) {
    assertClaimsAllowedForRoute(record.claimIds, routeId);
  }
}
if (new Set(faqRecords.map((record) => record.id)).size !== faqRecords.length) {
  throw new Error("FAQ records contain duplicate IDs");
}
