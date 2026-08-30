import { z } from "zod";

// cspell:ignore LTSC

import { assertClaimReferencesExist, assertClaimsAllowedForRoute } from "./claims";
import { productMediaManifest } from "./media";
import { prelaunchStripCopy } from "./releases";
import { routeIdSchema } from "./route-ids";
import { claimBoundCopySchema, claimIdSchema, mediaIdSchema, nonEmptyStringSchema } from "./schema";

export const homePageCopy = z
  .strictObject({
    hero: z.strictObject({
      eyebrow: nonEmptyStringSchema,
      headline: nonEmptyStringSchema,
      summary: nonEmptyStringSchema,
      supportingTruth: nonEmptyStringSchema,
      releaseNotice: nonEmptyStringSchema,
      mediaId: mediaIdSchema,
      claimIds: z.array(claimIdSchema).min(1),
    }),
    primaryCta: z.object({
      label: nonEmptyStringSchema,
      routeId: routeIdSchema,
    }),
    secondaryCta: z.object({
      label: nonEmptyStringSchema,
      routeId: routeIdSchema,
    }),
    pointOfView: z.strictObject({
      heading: nonEmptyStringSchema,
      copy: z.array(claimBoundCopySchema).min(1),
    }),
    closing: z.strictObject({
      heading: nonEmptyStringSchema,
      body: nonEmptyStringSchema,
      claimIds: z.array(claimIdSchema).min(1),
    }),
  })
  .parse({
    hero: {
      eyebrow: "Windows + Linux network boot from macOS",
      headline: "Turn a Mac into a network-boot control room.",
      summary:
        "Prepare Windows and Linux media, define controlled boot profiles, start services deliberately, and follow each x86 PC from firmware discovery to install outcome—while your router keeps DHCP lease authority.",
      supportingTruth: "Start, Stop and cleanup stay explicit.",
      releaseNotice: prelaunchStripCopy.text,
      mediaId: "media-control-room-preview",
      claimIds: [
        "claim-swift-native-control-plane",
        "claim-native-macos-app",
        "claim-mac-host-x86-client-boundary",
        "claim-proxydhcp-router-authority",
        "claim-explicit-service-control",
        "claim-managed-preparation",
        "claim-boot-profile-control",
        "claim-ubuntu-q1-qualified",
        "claim-windows-q2-qualified",
        "claim-state-separation",
        "claim-release-prelaunch",
        "claim-private-universal-host-package",
        "claim-signed-notarised-public-release",
      ],
    },
    primaryCta: {
      label: "See the workflow",
      routeId: "workflow",
    },
    secondaryCta: {
      label: "Explore the product",
      routeId: "product",
    },
    pointOfView: {
      heading: "The network-boot stack, made operable from one native Mac app",
      copy: [
        {
          text: "The SwiftUI app brings source preparation, boot profiles, trusted recipes, preflight, service control, session evidence and cleanup into one explicit workflow.",
          claimIds: [
            "claim-swift-native-control-plane",
            "claim-managed-preparation",
            "claim-boot-profile-control",
            "claim-recipe-pack-trust-boundary",
            "claim-explicit-service-control",
            "claim-state-separation",
          ],
        },
        {
          text: "The Mac hosts the control plane, separate x86 PCs are the clients, and your router keeps DHCP lease authority.",
          claimIds: ["claim-mac-host-x86-client-boundary", "claim-proxydhcp-router-authority"],
        },
        {
          text: "Current prepared material and a reviewed profile can be published again without rewriting the same installer to removable media.",
          claimIds: ["claim-managed-media-profile-reuse"],
        },
        {
          text: "Retained qualification is narrow: Ubuntu 24.04.4 Desktop amd64 and Windows 11 IoT Enterprise LTSC 2024 x64 through their reviewed QEMU UEFI routes.",
          claimIds: ["claim-ubuntu-q1-qualified", "claim-windows-q2-qualified"],
        },
      ],
    },
    closing: {
      heading: "Private evidence is not public availability",
      body: prelaunchStripCopy.detail,
      claimIds: [
        "claim-release-prelaunch",
        "claim-private-universal-host-package",
        "claim-signed-notarised-public-release",
      ],
    },
  });

export const homeProofSequence = z.array(claimBoundCopySchema).parse([
  {
    text: "The Mac hosts the control plane; x86 PCs are the network-boot clients.",
    claimIds: ["claim-mac-host-x86-client-boundary"],
  },
  {
    text: "Your router remains the DHCP lease authority.",
    claimIds: ["claim-proxydhcp-router-authority"],
  },
  {
    text: "Source classification, managed material and the selected boot profile remain distinct.",
    claimIds: [
      "claim-discovery-is-not-admission",
      "claim-managed-preparation",
      "claim-boot-profile-control",
    ],
  },
  {
    text: "A sealed generation can contain several eligible firmware-bounded menu entries.",
    claimIds: ["claim-multi-entry-active-generation"],
  },
  {
    text: "Current prepared material and a reviewed profile can be used for a later publication without rewriting the same installer to removable media.",
    claimIds: ["claim-managed-media-profile-reuse"],
  },
  {
    text: "Start, Stop and cleanup stay explicit.",
    claimIds: ["claim-explicit-service-control"],
  },
  {
    text: "Discovery, iPXE, transfer, setup and outcome remain separate evidence states.",
    claimIds: ["claim-state-separation", "claim-current-evidence-only"],
  },
]);

export const homeObjections = z
  .array(
    z.strictObject({
      question: nonEmptyStringSchema,
      answer: nonEmptyStringSchema,
      claimIds: z.array(claimIdSchema).min(1),
      routeId: routeIdSchema,
    }),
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
        "Retained qualification covers Ubuntu 24.04.4 Desktop amd64 and Windows 11 IoT Enterprise LTSC 2024 x64 through their reviewed QEMU UEFI routes. Other Linux families are detection-only, and physical clients remain open.",
      claimIds: [
        "claim-ubuntu-q1-qualified",
        "claim-windows-q2-qualified",
        "claim-broader-linux-qualified",
        "claim-physical-client-qualified",
      ],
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
    {
      question: "Can several PCs use one profile at once?",
      answer:
        "One generation can hold several eligible menu entries, but those entries are route alternatives, not simultaneous-client or fleet evidence.",
      claimIds: ["claim-multi-entry-active-generation"],
      routeId: "product",
    },
  ]);

export const homePageContent = homePageCopy;

export const homePageLoadingContent = z
  .strictObject({
    label: nonEmptyStringSchema,
    preserveLayout: z.literal(true),
  })
  .parse({
    label: "Loading current release evidence…",
    preserveLayout: true,
  });

export const homePageErrorContent = z
  .strictObject({
    heading: nonEmptyStringSchema,
    body: nonEmptyStringSchema,
    retryLabel: nonEmptyStringSchema,
    fallbackRouteId: routeIdSchema,
  })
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
