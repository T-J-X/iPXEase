import { z } from "zod";

import {
  assertClaimReferencesExist,
  assertClaimsAllowedForRoute,
  selectClaimDisclosure,
  selectVerifiedClaim,
  type PublicProductClaim,
} from "./claims";
import { productMediaManifest } from "./media";
import { routeIdSchema } from "./route-ids";
import {
  claimBoundCopySchema,
  claimIdSchema,
  faqIdSchema,
  mediaIdSchema,
  nonEmptyStringSchema,
} from "./schema";

const productSectionSchema = z
  .object({
    eyebrow: nonEmptyStringSchema,
    title: nonEmptyStringSchema,
    copy: z.array(claimBoundCopySchema).min(1),
  })
  .strict();

export const productStatement = z
  .object({
    eyebrow: nonEmptyStringSchema,
    headline: nonEmptyStringSchema,
    summary: nonEmptyStringSchema,
    releaseTruth: nonEmptyStringSchema,
    mediaId: mediaIdSchema,
    claimIds: z.array(claimIdSchema).min(1),
  })
  .strict()
  .parse({
    eyebrow: "Native network-boot control for macOS",
    headline: "Make network boot make sense",
    summary:
      "IPXEase keeps the path from source media to publication and observed client evidence explicit, while your router keeps DHCP authority.",
    releaseTruth: "IPXEase is in prelaunch. No public download is approved.",
    mediaId: "media-control-room-preview",
    claimIds: [
      "claim-native-macos-app",
      "claim-proxydhcp-router-authority",
      "claim-state-separation",
      "claim-release-prelaunch",
      "claim-public-download-available",
    ],
  });

export const productShortAnswer = productSectionSchema.parse({
  eyebrow: "The short answer",
  title: "A Mac control room with explicit authority",
  copy: [
    {
      text: "IPXEase is a native macOS application for preparing and publishing bounded network-boot choices.",
      claimIds: ["claim-native-macos-app", "claim-managed-preparation"],
    },
    {
      text: "It uses ProxyDHCP for boot discovery; your router remains responsible for address leases.",
      claimIds: ["claim-proxydhcp-router-authority"],
    },
    {
      text: "Opening the app is inert. Network listeners start and stop only through explicit actions.",
      claimIds: ["claim-explicit-service-control"],
    },
  ],
});

export const productEvidenceRibbon = z.array(claimBoundCopySchema).parse([
  {
    text: "Router remains DHCP authority",
    claimIds: ["claim-proxydhcp-router-authority"],
  },
  {
    text: "Explicit Start and Stop",
    claimIds: ["claim-explicit-service-control"],
  },
  {
    text: "Discovery is not admission",
    claimIds: ["claim-discovery-is-not-admission"],
  },
  {
    text: "Stale evidence does not stay green",
    claimIds: ["claim-current-evidence-only"],
  },
]);

export const productSituations = z
  .array(
    z
      .object({
        id: z.string().regex(/^situation-[a-z0-9]+(?:-[a-z0-9]+)*$/),
        title: nonEmptyStringSchema,
        situation: nonEmptyStringSchema,
        productResponse: nonEmptyStringSchema,
        claimIds: z.array(claimIdSchema).min(1),
      })
      .strict(),
  )
  .parse([
    {
      id: "situation-review-source-media",
      title: "You need to understand what was found",
      situation:
        "A folder contains possible source media, but observation alone cannot make it bootable.",
      productResponse:
        "IPXEase records discovery separately from verification, admission and preparation.",
      claimIds: ["claim-discovery-is-not-admission", "claim-state-separation"],
    },
    {
      id: "situation-prepare-without-overwrite",
      title: "You need prepared state without sacrificing the source",
      situation: "A selected source needs managed preparation before publication.",
      productResponse:
        "IPXEase creates separate managed state and preserves user-owned source media.",
      claimIds: ["claim-managed-preparation", "claim-user-media-preserved"],
    },
    {
      id: "situation-publish-bounded-choice",
      title: "You need to know what clients can actually see",
      situation:
        "Desired profiles have changed while network services may still expose an earlier menu.",
      productResponse:
        "IPXEase keeps desired configuration and the immutable active menu generation distinct.",
      claimIds: ["claim-immutable-active-menu", "claim-state-separation"],
    },
    {
      id: "situation-explain-blocked-path",
      title: "You need a reason, not a green light",
      situation: "A client path lacks current evidence or falls outside qualified boundaries.",
      productResponse:
        "IPXEase keeps the path blocked and separates observed evidence from a proven outcome.",
      claimIds: ["claim-current-evidence-only", "claim-unqualified-paths-fail-closed"],
    },
  ]);

export const productControlBoundaries = z
  .array(
    z
      .object({
        owner: z.enum(["ipxease", "router", "silent-never"]),
        label: nonEmptyStringSchema,
        facts: z.array(claimBoundCopySchema).min(1),
      })
      .strict(),
  )
  .parse([
    {
      owner: "ipxease",
      label: "IPXEase controls",
      facts: [
        {
          text: "Managed preparation for admitted source media.",
          claimIds: ["claim-managed-preparation"],
        },
        {
          text: "The immutable active boot-menu generation.",
          claimIds: ["claim-immutable-active-menu"],
        },
        {
          text: "Explicit listener Start and Stop actions.",
          claimIds: ["claim-explicit-service-control"],
        },
      ],
    },
    {
      owner: "router",
      label: "Your router controls",
      facts: [
        {
          text: "Address allocation and DHCP leases.",
          claimIds: ["claim-proxydhcp-router-authority"],
        },
      ],
    },
    {
      owner: "silent-never",
      label: "IPXEase never changes silently",
      facts: [
        {
          text: "Opening the app does not start network services.",
          claimIds: ["claim-explicit-service-control"],
        },
        {
          text: "Discovery does not admit or publish source media.",
          claimIds: ["claim-discovery-is-not-admission"],
        },
        {
          text: "Mutable desired profiles do not rewrite the active menu generation.",
          claimIds: ["claim-immutable-active-menu"],
        },
      ],
    },
  ]);

export const productCapabilityIndex = z
  .array(
    z
      .object({
        order: z.number().int().positive(),
        claimId: claimIdSchema,
        routeId: routeIdSchema,
      })
      .strict(),
  )
  .parse([
    { order: 1, claimId: "claim-native-macos-app", routeId: "product" },
    { order: 2, claimId: "claim-proxydhcp-router-authority", routeId: "product" },
    { order: 3, claimId: "claim-explicit-service-control", routeId: "product" },
    { order: 4, claimId: "claim-discovery-is-not-admission", routeId: "product" },
    { order: 5, claimId: "claim-managed-preparation", routeId: "product" },
    { order: 6, claimId: "claim-immutable-active-menu", routeId: "product" },
    { order: 7, claimId: "claim-current-evidence-only", routeId: "product" },
    { order: 8, claimId: "claim-user-media-preserved", routeId: "product" },
    { order: 9, claimId: "claim-unqualified-paths-fail-closed", routeId: "product" },
  ]);

export function selectProductCapabilities(at: Date = new Date()): PublicProductClaim[] {
  return productCapabilityIndex.map((item) => selectVerifiedClaim(item.claimId, item.routeId, at));
}

export const productRequirements = z
  .object({
    heading: nonEmptyStringSchema,
    facts: z.array(claimBoundCopySchema).min(1),
  })
  .strict()
  .parse({
    heading: "Requirements remain release-specific",
    facts: [
      {
        text: "IPXEase runs natively on macOS, but the exact supported macOS range and architectures await an approved public release manifest.",
        claimIds: ["claim-native-macos-app", "claim-exact-macos-release-support"],
      },
      {
        text: "The network keeps an existing router or equivalent service as DHCP lease authority.",
        claimIds: ["claim-proxydhcp-router-authority"],
      },
      {
        text: "Client, firmware and installation-path compatibility must come from current qualified evidence.",
        claimIds: ["claim-broad-client-compatibility", "claim-current-evidence-only"],
      },
    ],
  });

export const productLimitationsAndRecovery = z
  .array(
    z
      .object({
        id: z.string().regex(/^limitation-[a-z0-9]+(?:-[a-z0-9]+)*$/),
        title: nonEmptyStringSchema,
        limitation: nonEmptyStringSchema,
        nextAction: nonEmptyStringSchema,
        nextRouteId: routeIdSchema,
        claimIds: z.array(claimIdSchema).min(1),
      })
      .strict(),
  )
  .parse([
    {
      id: "limitation-no-public-release",
      title: "No public release",
      limitation: "No signed and notarised public artifact is approved for download.",
      nextAction: "Read the current release status and evidence requirements.",
      nextRouteId: "download",
      claimIds: [
        "claim-release-brand-identity",
        "claim-public-download-available",
        "claim-signed-notarised-public-release",
      ],
    },
    {
      id: "limitation-client-qualification",
      title: "Compatibility is evidence-bounded",
      limitation:
        "Broad client compatibility, Secure Boot and automated installation are not qualified.",
      nextAction: "Check approved release notes for current limitations when a release exists.",
      nextRouteId: "release-notes",
      claimIds: [
        "claim-broad-client-compatibility",
        "claim-secure-boot-qualified",
        "claim-automated-install-qualified",
      ],
    },
    {
      id: "limitation-windows-q2",
      title: "The latest Windows path remains open",
      limitation:
        "Build 91 reached attended Windows Setup through protected SMB and failed at the media-layout boundary.",
      nextAction: "Treat the path as unavailable until retained native evidence closes the gate.",
      nextRouteId: "support",
      claimIds: ["claim-windows-q2-qualified"],
    },
    {
      id: "limitation-safe-recovery",
      title: "Blocked does not mean destructive",
      limitation:
        "Unqualified paths stay blocked and trial expiry does not delete user-owned media.",
      nextAction: "Review the evidence, correct the bounded input, and prepare again.",
      nextRouteId: "workflow",
      claimIds: ["claim-unqualified-paths-fail-closed", "claim-user-media-preserved"],
    },
  ]);

export const productFaq = z
  .array(
    z
      .object({
        id: faqIdSchema,
        question: nonEmptyStringSchema,
        answer: nonEmptyStringSchema,
        claimIds: z.array(claimIdSchema).min(1),
        nextRouteId: routeIdSchema.nullable(),
      })
      .strict(),
  )
  .parse([
    {
      id: "faq-product-dhcp",
      question: "Will IPXEase take over DHCP?",
      answer:
        "No. IPXEase uses ProxyDHCP for boot discovery while your router remains responsible for address leases.",
      claimIds: ["claim-proxydhcp-router-authority"],
      nextRouteId: "workflow",
    },
    {
      id: "faq-product-opening-app",
      question: "Does opening the app start network services?",
      answer: "No. Opening IPXEase is inert; Start and Stop are explicit actions.",
      claimIds: ["claim-explicit-service-control"],
      nextRouteId: "security",
    },
    {
      id: "faq-product-client-support",
      question: "Which clients can IPXEase boot?",
      answer:
        "A public support matrix is not approved. Local foundations do not qualify every operating system, firmware or installation path.",
      claimIds: ["claim-broad-client-compatibility", "claim-current-evidence-only"],
      nextRouteId: "release-notes",
    },
    {
      id: "faq-product-media-safety",
      question: "Will discovery or trial expiry delete my media?",
      answer:
        "No. Discovery, reconciliation and trial expiry preserve user-owned media and application data.",
      claimIds: ["claim-user-media-preserved"],
      nextRouteId: "support",
    },
    {
      id: "faq-product-download",
      question: "Can I download IPXEase now?",
      answer:
        "No. IPXEase is in prelaunch and no signed, notarised public release has passed the required gates.",
      claimIds: [
        "claim-release-prelaunch",
        "claim-release-brand-identity",
        "claim-public-download-available",
        "claim-signed-notarised-public-release",
      ],
      nextRouteId: "download",
    },
  ]);

export function selectProductLimitations(at: Date = new Date()): PublicProductClaim[] {
  return [
    "claim-release-brand-identity",
    "claim-public-download-available",
    "claim-signed-notarised-public-release",
    "claim-broad-client-compatibility",
    "claim-secure-boot-qualified",
    "claim-automated-install-qualified",
    "claim-windows-q2-qualified",
  ].map((claimId) => selectClaimDisclosure(claimId, "product", at));
}

export const productClaimReferences = [
  ...productStatement.claimIds,
  ...productShortAnswer.copy.flatMap((item) => item.claimIds),
  ...productEvidenceRibbon.flatMap((item) => item.claimIds),
  ...productSituations.flatMap((item) => item.claimIds),
  ...productControlBoundaries.flatMap((group) => group.facts.flatMap((item) => item.claimIds)),
  ...productCapabilityIndex.map((item) => item.claimId),
  ...productRequirements.facts.flatMap((item) => item.claimIds),
  ...productLimitationsAndRecovery.flatMap((item) => item.claimIds),
  ...productFaq.flatMap((item) => item.claimIds),
] as const;
assertClaimReferencesExist(productClaimReferences);
assertClaimsAllowedForRoute(productClaimReferences, "product");

if (!productMediaManifest.some((item) => item.id === productStatement.mediaId)) {
  throw new Error(`Product statement references missing media ${productStatement.mediaId}`);
}
