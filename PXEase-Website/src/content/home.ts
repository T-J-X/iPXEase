import { z } from "zod";

// cspell:ignore LTSC OVMF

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

const homeJourneyItemSchema = z.strictObject({
  detail: nonEmptyStringSchema,
  title: nonEmptyStringSchema,
});

export const homeBuyerJourneyContent = z
  .strictObject({
    hero: z.strictObject({
      definition: nonEmptyStringSchema,
      eyebrow: nonEmptyStringSchema,
      facts: z.array(nonEmptyStringSchema).length(3),
      previewHeading: nonEmptyStringSchema,
      previewSummary: nonEmptyStringSchema,
      summary: nonEmptyStringSchema,
    }),
    fit: z.strictObject({
      eyebrow: nonEmptyStringSchema,
      heading: nonEmptyStringSchema,
      notYet: z.strictObject({
        detail: nonEmptyStringSchema,
        title: nonEmptyStringSchema,
      }),
      summary: nonEmptyStringSchema,
    }),
    boundary: z.strictObject({
      eyebrow: nonEmptyStringSchema,
      heading: nonEmptyStringSchema,
      nodes: z.array(homeJourneyItemSchema).length(3),
      summary: nonEmptyStringSchema,
    }),
    workflow: z.strictObject({
      eyebrow: nonEmptyStringSchema,
      heading: nonEmptyStringSchema,
      steps: z.array(homeJourneyItemSchema).length(3),
      summary: nonEmptyStringSchema,
    }),
    gates: z.strictObject({
      adHocHeading: nonEmptyStringSchema,
      adHocSteps: z.array(nonEmptyStringSchema).length(4),
      eyebrow: nonEmptyStringSchema,
      heading: nonEmptyStringSchema,
      managedHeading: nonEmptyStringSchema,
      managedSteps: z.array(nonEmptyStringSchema).length(4),
      summary: nonEmptyStringSchema,
    }),
    qualification: z.strictObject({
      eyebrow: nonEmptyStringSchema,
      heading: nonEmptyStringSchema,
      note: nonEmptyStringSchema,
      open: z.array(homeJourneyItemSchema).length(4),
      openHeading: nonEmptyStringSchema,
      qualified: z.array(homeJourneyItemSchema).length(2),
      qualifiedHeading: nonEmptyStringSchema,
      summary: nonEmptyStringSchema,
    }),
    pricing: z.strictObject({
      eyebrow: nonEmptyStringSchema,
      heading: nonEmptyStringSchema,
      summary: nonEmptyStringSchema,
    }),
    availability: z.strictObject({
      eyebrow: nonEmptyStringSchema,
      releaseLinkLabel: nonEmptyStringSchema,
      summary: nonEmptyStringSchema,
    }),
  })
  .parse({
    hero: {
      definition:
        "A native Mac control plane for preparing, publishing and observing bounded network-boot routes to separate x86 targets.",
      eyebrow: "Windows + Ubuntu Network Boot From macOS",
      facts: [
        "The Mac hosts the control plane",
        "Your router keeps DHCP leases",
        "The x86 target supplies the boot evidence",
      ],
      previewHeading: "Source to Session, One Visible Route",
      previewSummary:
        "A conceptual product view of the handoffs IPXEase controls, the authority it leaves with your router, and the evidence it waits to observe.",
      summary:
        "Prepare named Windows and Ubuntu media, define a controlled boot profile, start services deliberately, and follow a reviewed QEMU/OVMF UEFI route from firmware discovery to outcome—while your router keeps DHCP lease authority.",
    },
    fit: {
      eyebrow: "Where IPXEase Fits",
      heading: "For Operators Who Want a Known Route They Can Inspect and Repeat",
      notYet: {
        title: "Not a Fleet Promise",
        detail:
          "IPXEase is not yet evidence for physical-device compatibility, simultaneous clients, broad Linux support, Secure Boot or fleet throughput.",
      },
      summary:
        "IPXEase fits deliberate home-lab, evaluation and operator workflows where one Mac prepares a bounded route, one existing router remains in charge of leases, and each observed handoff matters.",
    },
    boundary: {
      eyebrow: "The Authority Boundary",
      heading: "The Mac Hosts. The Router Leases. The x86 Target Boots.",
      nodes: [
        {
          title: "Mac · IPXEase Control Plane",
          detail:
            "Inspects source media, prepares managed material, seals a generation, controls Start and Stop, and records current evidence.",
        },
        {
          title: "Existing Router · DHCP Authority",
          detail:
            "Continues to allocate addresses and issue DHCP leases. IPXEase supplies bounded boot metadata and admitted delivery services.",
        },
        {
          title: "Separate x86 Target · Boot Client",
          detail:
            "Makes the firmware boot request and produces the protocol, transfer, setup and outcome evidence for its selected route.",
        },
      ],
      summary:
        "IPXEase makes ownership visible before any service starts, so a prepared source, an active publication and an observed outcome never collapse into one vague ready state.",
    },
    workflow: {
      eyebrow: "How to Use IPXEase",
      heading: "Inspect, Publish, Then Follow the Evidence",
      steps: [
        {
          title: "Inspect and Prepare",
          detail:
            "Classify source media, build managed material, and preserve the distinction between discovered and admitted inputs.",
        },
        {
          title: "Publish and Start",
          detail:
            "Preflight one sealed generation, then start it explicitly; active publication stays immutable until Stop.",
        },
        {
          title: "Observe, Stop and Reconcile",
          detail:
            "Read discovery, transfer, setup and outcome as separate evidence, then stop and reconcile admitted resources.",
        },
      ],
      summary:
        "The homepage keeps the route to three operator decisions. The complete five-stage evidence ledger lives in the workflow guide.",
    },
    gates: {
      adHocHeading: "Removable-Media or Ad-Hoc Loop",
      adHocSteps: [
        "Write the installer to removable media.",
        "Carry it to the intended machine and choose a boot path.",
        "Retry after a change or an unclear failure.",
        "Reconstruct where the route stopped from scattered clues.",
      ],
      eyebrow: "Why Explicit Gates Matter",
      heading: "Trade an Opaque Repeat Loop for Named Decisions",
      managedHeading: "IPXEase Bounded Route",
      managedSteps: [
        "Inspect and prepare without treating discovery as publication.",
        "Preflight a sealed generation before an explicit Start.",
        "Observe discovery, iPXE, transfer, setup and outcome separately.",
        "Stop, revoke admitted resources and reconcile the final evidence.",
      ],
      summary:
        "The benefit is not a blanket speed claim. It is a route you can reuse, stop and diagnose without silently promoting preparation or partial activity to success.",
    },
    qualification: {
      eyebrow: "Qualified Versus Open",
      heading: "Two Retained Virtual Routes, Clearly Bounded",
      note: "A qualified QEMU/OVMF UEFI route is not physical-device acceptance and does not establish broader operating-system, firmware or fleet support.",
      open: [
        {
          title: "Physical x86 Devices",
          detail: "Physical-client acceptance remains open.",
        },
        {
          title: "Broader Linux Families",
          detail: "Debian, Fedora, Arch and derivative families remain detection-only.",
        },
        {
          title: "Secure Boot",
          detail: "Secure Boot remains unsupported for production.",
        },
        {
          title: "Simultaneous Clients and Fleets",
          detail: "Concurrent-client behaviour, fleet scale and throughput remain unqualified.",
        },
      ],
      openHeading: "Still Open",
      qualified: [
        {
          title: "Ubuntu 24.04.4 Desktop amd64",
          detail: "Retained attended and unattended QEMU/OVMF UEFI route.",
        },
        {
          title: "Windows 11 IoT Enterprise LTSC 2024 x64",
          detail: "Retained attended and unattended protected-SMB QEMU/OVMF UEFI route.",
        },
      ],
      qualifiedHeading: "Retained Qualification",
      summary:
        "Qualification names the exact image, architecture, firmware and virtual route that produced retained evidence. Everything else stays visibly open.",
    },
    pricing: {
      eyebrow: "Planning Prices",
      heading: "Choose a Rights Path, Not a Checkout Button",
      summary:
        "These owner-reviewed launch prices help with planning. Checkout remains unavailable until the public release and commerce gates pass.",
    },
    availability: {
      eyebrow: "Truthful Availability",
      releaseLinkLabel: "Read the Release Status",
      summary:
        "The private R0 evidence does not unlock a public artifact. The release page remains the authority for signing, notarisation, compatibility and download availability.",
    },
  });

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
