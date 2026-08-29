import { z } from "zod";

import { assertClaimReferencesExist, assertClaimsAllowedForRoute } from "./claims";
import { routeIdSchema } from "./route-ids";
import {
  claimBoundCopySchema,
  claimIdSchema,
  faqIdSchema,
  nonEmptyStringSchema,
} from "./schema";

const routeCardSchema = z
  .object({
    title: nonEmptyStringSchema,
    body: nonEmptyStringSchema,
    routeId: routeIdSchema,
    ctaLabel: nonEmptyStringSchema,
  })
  .strict();

export const securityPageContent = z
  .object({
    eyebrow: nonEmptyStringSchema,
    headline: nonEmptyStringSchema,
    summary: nonEmptyStringSchema,
    boundaries: z.array(claimBoundCopySchema).min(1),
    releaseHeading: nonEmptyStringSchema,
    releaseBody: nonEmptyStringSchema,
    reportingHeading: nonEmptyStringSchema,
    reportingBody: nonEmptyStringSchema,
    reportingRouteId: routeIdSchema,
    claimIds: z.array(claimIdSchema).min(1),
  })
  .strict()
  .parse({
    eyebrow: "Trust boundaries",
    headline: "Security claims need current evidence",
    summary:
      "IPXEase keeps network authority, service control, publication state and observed outcomes distinct. Unqualified paths fail closed.",
    boundaries: [
      {
        text: "Your router remains responsible for DHCP address leases.",
        claimIds: ["claim-proxydhcp-router-authority"],
      },
      {
        text: "Opening IPXEase does not start network listeners.",
        claimIds: ["claim-explicit-service-control"],
      },
      {
        text: "The active menu is an immutable generation, separate from mutable desired profiles.",
        claimIds: ["claim-immutable-active-menu"],
      },
      {
        text: "Stale observations do not remain healthy or successful.",
        claimIds: ["claim-current-evidence-only"],
      },
      {
        text: "Unsupported Secure Boot, automation, image and custom-script paths stay blocked.",
        claimIds: ["claim-unqualified-paths-fail-closed"],
      },
    ],
    releaseHeading: "No public signing claim yet",
    releaseBody:
      "Local app and package evidence does not prove a signed, notarised, Gatekeeper-ready public release.",
    reportingHeading: "Report a security concern",
    reportingBody:
      "Use the support contact route and avoid including licence keys, passwords, media contents or other secrets. A dedicated security address is not configured yet.",
    reportingRouteId: "support-contact",
    claimIds: [
      "claim-signed-notarised-public-release",
      "claim-support-service-level",
    ],
  });

export const supportIndexContent = z
  .object({
    eyebrow: nonEmptyStringSchema,
    headline: nonEmptyStringSchema,
    summary: nonEmptyStringSchema,
    routes: z.array(routeCardSchema).min(1),
    releaseNotice: nonEmptyStringSchema,
    claimIds: z.array(claimIdSchema).min(1),
  })
  .strict()
  .parse({
    eyebrow: "Support",
    headline: "Start with the boundary you can see",
    summary:
      "Choose licensing, account, release or contact help. IPXEase is in prelaunch, so public download and paid-plan support are not active.",
    routes: [
      {
        title: "Licensing help",
        body: "Understand the planned trial, activation, devices, expiry and recovery boundaries.",
        routeId: "support-licensing",
        ctaLabel: "Read licensing help",
      },
      {
        title: "Release status",
        body: "Check whether a verified release, macOS range and download evidence exist.",
        routeId: "download",
        ctaLabel: "Check release status",
      },
      {
        title: "Account",
        body: "Sign in for authorised account, billing, licence and device records when available.",
        routeId: "account",
        ctaLabel: "Open account",
      },
      {
        title: "Contact",
        body: "Send a bounded request without including secrets or user-media contents.",
        routeId: "support-contact",
        ctaLabel: "Contact support",
      },
    ],
    releaseNotice: "No support response time or compatibility outcome is promised.",
    claimIds: [
      "claim-release-prelaunch",
      "claim-public-download-available",
      "claim-support-service-level",
      "claim-broad-client-compatibility",
    ],
  });

export const licensingSupportContent = z
  .object({
    eyebrow: nonEmptyStringSchema,
    headline: nonEmptyStringSchema,
    intro: nonEmptyStringSchema,
    facts: z.array(claimBoundCopySchema).min(1),
    accountRouteId: routeIdSchema,
    contactRouteId: routeIdSchema,
  })
  .strict()
  .parse({
    eyebrow: "Licensing help",
    headline: "Activation starts rights; it does not erase your work",
    intro:
      "The public licensing service is not live. These owner-approved boundaries remain subject to implementation and qualified legal review.",
    facts: [
      {
        text: "The 14-day no-card trial starts at first successful activation, not account creation or download.",
        claimIds: ["claim-trial-launch-terms"],
      },
      {
        text: "Personal is a current-major perpetual right for one person and two active Macs, with 12 months of updates.",
        claimIds: ["claim-personal-launch-terms"],
      },
      {
        text: "Pro is planned for one commercial operator and five active Macs while subscribed.",
        claimIds: ["claim-pro-launch-terms"],
      },
      {
        text: "Trial expiry and licensing recovery preserve user-owned media and application data.",
        claimIds: ["claim-user-media-preserved"],
      },
      {
        text: "Business organisation and signed offline-file controls remain planned.",
        claimIds: [
          "claim-business-organisation-controls",
          "claim-business-offline-licence",
        ],
      },
    ],
    accountRouteId: "account-licence",
    contactRouteId: "support-contact",
  });

export const supportContactContent = z
  .object({
    eyebrow: nonEmptyStringSchema,
    headline: nonEmptyStringSchema,
    summary: nonEmptyStringSchema,
    deliveryStatus: z.literal("pending-email-integration"),
    unavailableMessage: nonEmptyStringSchema,
    safeToInclude: z.array(nonEmptyStringSchema).min(1),
    neverInclude: z.array(nonEmptyStringSchema).min(1),
    responseNotice: nonEmptyStringSchema,
    claimIds: z.array(claimIdSchema).min(1),
  })
  .strict()
  .parse({
    eyebrow: "Contact support",
    headline: "Describe the boundary, not your secrets",
    summary:
      "A support-delivery provider and public address are not configured yet. The form must remain disabled until verified delivery, consent and retention controls exist.",
    deliveryStatus: "pending-email-integration",
    unavailableMessage: "Support request delivery is not available yet.",
    safeToInclude: [
      "IPXEase screen or workflow stage",
      "A safe request ID shown by the website",
      "Observed result with secrets removed",
      "Whether the issue is account, licensing, release or security related",
    ],
    neverInclude: [
      "Passwords, passkeys or recovery codes",
      "Licence keys or session tokens",
      "Private keys or vendor credentials",
      "User-media contents or unnecessary personal data",
    ],
    responseNotice: "No response time or service level is promised.",
    claimIds: ["claim-support-service-level", "claim-release-prelaunch"],
  });

export const supportFaq = z
  .array(
    z
      .object({
        id: faqIdSchema,
        question: nonEmptyStringSchema,
        answer: nonEmptyStringSchema,
        claimIds: z.array(claimIdSchema).min(1),
        routeId: routeIdSchema,
      })
      .strict(),
  )
  .parse([
    {
      id: "faq-support-download",
      question: "Where can I download IPXEase?",
      answer: "There is no approved public download while IPXEase remains in prelaunch.",
      claimIds: ["claim-release-prelaunch", "claim-public-download-available"],
      routeId: "download",
    },
    {
      id: "faq-support-compatibility",
      question: "Is my client or macOS version supported?",
      answer:
        "No public support matrix or exact macOS range is approved. Use only the requirements and limitations attached to a future verified release.",
      claimIds: ["claim-broad-client-compatibility", "claim-exact-macos-release-support"],
      routeId: "release-notes",
    },
    {
      id: "faq-support-sla",
      question: "When will support reply?",
      answer: "No response-time or service-level commitment is published.",
      claimIds: ["claim-support-service-level"],
      routeId: "support-contact",
    },
  ]);

assertClaimReferencesExist([
  ...securityPageContent.boundaries.flatMap((item) => item.claimIds),
  ...securityPageContent.claimIds,
  ...supportIndexContent.claimIds,
  ...licensingSupportContent.facts.flatMap((item) => item.claimIds),
  ...supportContactContent.claimIds,
  ...supportFaq.flatMap((item) => item.claimIds),
]);
assertClaimsAllowedForRoute(
  [
    ...securityPageContent.boundaries.flatMap((item) => item.claimIds),
    ...securityPageContent.claimIds,
  ],
  "security",
);
assertClaimsAllowedForRoute(supportIndexContent.claimIds, "support");
assertClaimsAllowedForRoute(
  licensingSupportContent.facts.flatMap((item) => item.claimIds),
  "support-licensing",
);
assertClaimsAllowedForRoute(supportContactContent.claimIds, "support-contact");
assertClaimsAllowedForRoute(
  supportFaq.flatMap((item) => item.claimIds),
  "support",
);
