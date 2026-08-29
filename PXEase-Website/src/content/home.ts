import { z } from "zod";

import { assertClaimReferencesExist, assertClaimsAllowedForRoute } from "./claims";
import { productMediaManifest } from "./media";
import { releaseCtas } from "./releases";
import { routeIdSchema } from "./route-ids";
import {
  claimBoundCopySchema,
  claimIdSchema,
  mediaIdSchema,
  nonEmptyStringSchema,
} from "./schema";

export const homePageCopy = z
  .object({
    hero: z
      .object({
        eyebrow: nonEmptyStringSchema,
        headline: nonEmptyStringSchema,
        summary: nonEmptyStringSchema,
        releaseNotice: nonEmptyStringSchema,
        mediaId: mediaIdSchema,
        claimIds: z.array(claimIdSchema).min(1),
      })
      .strict(),
    primaryCta: z.object({
      label: nonEmptyStringSchema,
      routeId: routeIdSchema,
    }),
    secondaryCta: z.object({
      label: nonEmptyStringSchema,
      routeId: routeIdSchema,
    }),
    pointOfView: z
      .object({
        heading: nonEmptyStringSchema,
        copy: z.array(claimBoundCopySchema).min(1),
      })
      .strict(),
    closing: z
      .object({
        heading: nonEmptyStringSchema,
        body: nonEmptyStringSchema,
        claimIds: z.array(claimIdSchema).min(1),
      })
      .strict(),
  })
  .strict()
  .parse({
    hero: {
      eyebrow: "Native network-boot control for macOS",
      headline: "Make network boot make sense",
      summary:
        "IPXEase is a native Mac control room that keeps preparation, publication and boot evidence explicit.",
      releaseNotice: "IPXEase is in prelaunch. No public download is approved.",
      mediaId: "media-control-room-preview",
      claimIds: [
        "claim-native-macos-app",
        "claim-state-separation",
        "claim-release-prelaunch",
        "claim-public-download-available",
      ],
    },
    primaryCta: {
      label: releaseCtas.prelaunch.label,
      routeId: releaseCtas.prelaunch.routeId,
    },
    secondaryCta: { label: "See how the workflow fits together", routeId: "workflow" },
    pointOfView: {
      heading: "Authority should stay visible",
      copy: [
        {
          text: "Your router keeps DHCP lease authority while IPXEase handles boot discovery through ProxyDHCP.",
          claimIds: ["claim-proxydhcp-router-authority"],
        },
        {
          text: "Opening the app does nothing to the network until you explicitly start services.",
          claimIds: ["claim-explicit-service-control"],
        },
        {
          text: "Prepared, published, observed and proven states remain separate, so one green badge cannot hide a missing boundary.",
          claimIds: ["claim-state-separation", "claim-current-evidence-only"],
        },
      ],
    },
    closing: {
      heading: "Release truth comes before conversion",
      body: "The trial opens only after a signed, notarised release and its compatibility evidence pass the public gates.",
      claimIds: [
        "claim-release-prelaunch",
        "claim-signed-notarised-public-release",
        "claim-broad-client-compatibility",
      ],
    },
  });

export const homeProofSequence = z.array(claimBoundCopySchema).parse([
  {
    text: "Your router remains the DHCP lease authority.",
    claimIds: ["claim-proxydhcp-router-authority"],
  },
  {
    text: "IPXEase starts listeners only through an explicit command.",
    claimIds: ["claim-explicit-service-control"],
  },
  {
    text: "Media readiness and active publication remain separate.",
    claimIds: ["claim-managed-preparation", "claim-immutable-active-menu"],
  },
  {
    text: "Current evidence distinguishes observed activity from a proven client outcome.",
    claimIds: ["claim-state-separation", "claim-current-evidence-only"],
  },
]);

export const homeObjections = z
  .array(
    z
      .object({
        question: nonEmptyStringSchema,
        answer: nonEmptyStringSchema,
        claimIds: z.array(claimIdSchema).min(1),
        routeId: routeIdSchema,
      })
      .strict(),
  )
  .parse([
    {
      question: "Will it take over DHCP?",
      answer: "No. ProxyDHCP leaves address leases with your router.",
      claimIds: ["claim-proxydhcp-router-authority"],
      routeId: "product",
    },
    {
      question: "What can it boot?",
      answer:
        "No broad support matrix is approved. Compatibility will be published only from current release evidence.",
      claimIds: ["claim-broad-client-compatibility", "claim-current-evidence-only"],
      routeId: "release-notes",
    },
    {
      question: "Can I try it safely?",
      answer:
        "The planned launch trial needs no card, starts at first successful activation and preserves user-owned media after expiry.",
      claimIds: ["claim-trial-launch-terms", "claim-user-media-preserved"],
      routeId: "pricing",
    },
    {
      question: "Is a signed app available?",
      answer: "No signed and notarised public release is approved yet.",
      claimIds: ["claim-signed-notarised-public-release"],
      routeId: "download",
    },
  ]);

export const homePageContent = homePageCopy;

export const homePageLoadingContent = z
  .object({
    label: nonEmptyStringSchema,
    preserveLayout: z.literal(true),
  })
  .strict()
  .parse({
    label: "Loading current release evidence…",
    preserveLayout: true,
  });

export const homePageErrorContent = z
  .object({
    heading: nonEmptyStringSchema,
    body: nonEmptyStringSchema,
    retryLabel: nonEmptyStringSchema,
    fallbackRouteId: routeIdSchema,
  })
  .strict()
  .parse({
    heading: "Current release evidence is unavailable",
    body: "No download or trial availability will be inferred. Try again or read the support guidance.",
    retryLabel: "Try again",
    fallbackRouteId: "support",
  });

assertClaimReferencesExist([
  ...homePageCopy.hero.claimIds,
  ...homePageCopy.pointOfView.copy.flatMap((item) => item.claimIds),
  ...homePageCopy.closing.claimIds,
  ...homeProofSequence.flatMap((item) => item.claimIds),
  ...homeObjections.flatMap((item) => item.claimIds),
]);
assertClaimsAllowedForRoute(
  [
    ...homePageCopy.hero.claimIds,
    ...homePageCopy.pointOfView.copy.flatMap((item) => item.claimIds),
    ...homePageCopy.closing.claimIds,
    ...homeProofSequence.flatMap((item) => item.claimIds),
    ...homeObjections.flatMap((item) => item.claimIds),
  ],
  "home",
);

if (!productMediaManifest.some((item) => item.id === homePageCopy.hero.mediaId)) {
  throw new Error(`Home page references missing media ${homePageCopy.hero.mediaId}`);
}
