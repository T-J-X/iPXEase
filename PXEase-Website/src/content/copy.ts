import { z } from "zod";

import { routeIdSchema } from "./route-ids";
import { nonEmptyStringSchema } from "./schema";

export const pageCopyBriefSchema = z
  .object({
    routeId: routeIdSchema,
    pageJob: nonEmptyStringSchema,
    audienceQuestion: nonEmptyStringSchema,
    requiredSections: z.array(nonEmptyStringSchema).min(1),
    proofRule: nonEmptyStringSchema,
    prohibitedContent: z.array(nonEmptyStringSchema).min(1),
  })
  .strict();

export type PageCopyBrief = z.infer<typeof pageCopyBriefSchema>;

export const pageCopyBriefs = z.array(pageCopyBriefSchema).parse([
  {
    routeId: "home",
    pageJob: "Explain the product point of view and current release truth in one scan.",
    audienceQuestion: "What is IPXEase, why should I trust it, and can I use it now?",
    requiredSections: [
      "Outcome-led hero",
      "Authority evidence",
      "Workflow sequence",
      "Objections",
      "Release-state CTA",
    ],
    proofRule: "Use verified capability records and the current release-state selector only.",
    prohibitedContent: [
      "Adoption metrics",
      "Testimonial",
      "Compatibility summary",
      "Available-now language",
    ],
  },
  {
    routeId: "product",
    pageJob: "Explain what IPXEase controls, what it observes, and where evidence stops.",
    audienceQuestion: "Where does IPXEase fit in my network-boot workflow?",
    requiredSections: [
      "Product statement",
      "Short answer",
      "Evidence ribbon",
      "Situations",
      "Control boundaries",
      "Capabilities",
      "Requirements",
      "Limitations",
      "FAQ",
    ],
    proofRule: "Every factual unit carries a current claim ID or explicit limitation ID.",
    prohibitedContent: [
      "Unqualified client support",
      "Decorative metrics",
      "Unlabelled product preview",
      "Roadmap as capability",
    ],
  },
  {
    routeId: "workflow",
    pageJob: "Teach the evidence-led operating sequence and recovery route.",
    audienceQuestion:
      "What changes at each stage, who has authority, and what happens when it blocks?",
    requiredSections: [
      "Operational overview",
      "Discover",
      "Prepare",
      "Publish",
      "Observe",
      "Diagnose and recover",
      "Requirements",
    ],
    proofRule:
      "Each stage names input, authority, action, evidence, blocked/degraded state and next action.",
    prohibitedContent: [
      "One success state",
      "Animation-owned content",
      "Unsupported outcome demonstration",
    ],
  },
  {
    routeId: "pricing",
    pageJob: "Make owner-approved prices and exact rights comparable without enabling checkout.",
    audienceQuestion: "Which plan fits, what does it cost, and what remains pending?",
    requiredSections: [
      "Four plan summaries",
      "Local preview state",
      "Exact comparison",
      "Terms",
      "FAQ",
    ],
    proofRule: "Use source-authored plan records and Paddle PricePreview for live local totals.",
    prohibitedContent: [
      "Browser tax arithmetic",
      "Fake discount",
      "Lifetime",
      "Enabled checkout",
      "Planned right as shipped",
    ],
  },
  {
    routeId: "business",
    pageJob: "Explain the planned organisation offer and its unresolved operational gates.",
    audienceQuestion: "What would Business add, and can my organisation buy it?",
    requiredSections: [
      "Planned base",
      "Ownership",
      "Transfers",
      "Procurement",
      "Offline licensing",
      "Support boundary",
      "FAQ",
    ],
    proofRule: "Label every unshipped organisation differentiator as planned.",
    prohibitedContent: ["Available-now claim", "Support SLA", "Tax promise", "Air-gap guarantee"],
  },
  {
    routeId: "security",
    pageJob: "Explain trust boundaries, current release evidence and a safe reporting route.",
    audienceQuestion: "What authority does IPXEase have and which security claims are proven?",
    requiredSections: [
      "Authority boundaries",
      "Fail-closed behaviour",
      "Evidence age",
      "Release signing status",
      "Reporting",
    ],
    proofRule: "Use current native evidence; local package work is not a public release badge.",
    prohibitedContent: [
      "Security badge",
      "Secure-by-default slogan",
      "Public notarisation claim",
      "Response-time promise",
    ],
  },
  {
    routeId: "support",
    pageJob: "Route a person to bounded licensing, account, release or contact help.",
    audienceQuestion: "Where should I go without exposing secrets?",
    requiredSections: [
      "Help routes",
      "Current release notice",
      "Common questions",
      "Safe contact boundary",
    ],
    proofRule: "Never imply a live support operation, entitlement or compatibility outcome.",
    prohibitedContent: [
      "SLA",
      "Live chat claim",
      "Public email placeholder",
      "Account-existence disclosure",
    ],
  },
  {
    routeId: "not-found",
    pageJob: "Return a real 404 and provide safe recovery routes.",
    audienceQuestion: "Where can I go from an address that does not exist?",
    requiredSections: [
      "Clear 404 heading",
      "Short explanation",
      "Home",
      "Product",
      "Support",
      "Account",
    ],
    proofRule: "The HTTP status remains 404; the copy does not pretend the route exists.",
    prohibitedContent: ["Search-result indexing", "Automatic redirect", "Blame language"],
  },
  {
    routeId: "global-error",
    pageJob: "Explain a safe failure and offer bounded retry or support actions.",
    audienceQuestion: "Did my action complete, and what can I do next?",
    requiredSections: [
      "Safe-failure heading",
      "No-success assurance",
      "Retry",
      "Support",
      "Safe request ID",
    ],
    proofRule: "Do not claim success after an uncertain mutation and never expose stack details.",
    prohibitedContent: ["Secret or path", "Raw exception", "Account existence", "False success"],
  },
]);

export const errorStateCopy = z
  .object({
    notFound: z
      .object({
        heading: nonEmptyStringSchema,
        body: nonEmptyStringSchema,
        actions: z.array(routeIdSchema).min(1),
      })
      .strict(),
    globalError: z
      .object({
        heading: nonEmptyStringSchema,
        body: nonEmptyStringSchema,
        requestIdLabel: nonEmptyStringSchema,
        retryLabel: nonEmptyStringSchema,
        supportRouteId: routeIdSchema,
      })
      .strict(),
    sessionExpired: z
      .object({
        heading: nonEmptyStringSchema,
        body: nonEmptyStringSchema,
        actionRouteId: routeIdSchema,
      })
      .strict(),
    accessDenied: z
      .object({
        heading: nonEmptyStringSchema,
        body: nonEmptyStringSchema,
        actionRouteId: routeIdSchema,
      })
      .strict(),
  })
  .strict()
  .parse({
    notFound: {
      heading: "No boot route for this address",
      body: "The page does not exist. Choose a known route to continue.",
      actions: ["home", "product", "support", "account"],
    },
    globalError: {
      heading: "The control path failed safely",
      body: "The request did not complete. Retry, or share the safe request ID with support.",
      requestIdLabel: "Request ID",
      retryLabel: "Try again",
      supportRouteId: "support-contact",
    },
    sessionExpired: {
      heading: "Your secure session ended",
      body: "Sign in again. Only safe, non-sensitive form data may be restored.",
      actionRouteId: "login",
    },
    accessDenied: {
      heading: "You do not have permission for this action",
      body: "Return to your account or ask an organisation owner for help.",
      actionRouteId: "account",
    },
  });
