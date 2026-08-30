import { z } from "zod";

// cspell:ignore LTSC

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
import { prelaunchStripCopy } from "./releases";

const productSectionSchema = z.strictObject({
  eyebrow: nonEmptyStringSchema,
  title: nonEmptyStringSchema,
  copy: z.array(claimBoundCopySchema).min(1),
});

export const productFeatureTruthSchema = z.strictObject({
  id: z.string().regex(/^feature-[a-z0-9]+(?:-[a-z0-9]+)*$/),
  label: nonEmptyStringSchema,
  body: nonEmptyStringSchema,
  boundary: nonEmptyStringSchema.nullable(),
  claimIds: z.array(claimIdSchema).min(1),
});

export const productStatement = z
  .strictObject({
    eyebrow: nonEmptyStringSchema,
    headline: nonEmptyStringSchema,
    summary: nonEmptyStringSchema,
    releaseTruth: nonEmptyStringSchema,
    mediaId: mediaIdSchema,
    claimIds: z.array(claimIdSchema).min(1),
  })
  .parse({
    eyebrow: "Product",
    headline: "The network-boot stack, made operable from one native Mac app.",
    summary:
      "Source preparation, trusted recipes, boot profiles, generated iPXE menus, bounded listeners, session evidence and cleanup form one explicit, reversible workflow.",
    releaseTruth: prelaunchStripCopy.text,
    mediaId: "media-control-room-preview",
    claimIds: [
      "claim-swift-native-control-plane",
      "claim-native-macos-app",
      "claim-mac-host-x86-client-boundary",
      "claim-proxydhcp-router-authority",
      "claim-explicit-service-control",
      "claim-boot-profile-control",
      "claim-multi-entry-active-generation",
      "claim-managed-media-profile-reuse",
      "claim-state-separation",
      "claim-release-prelaunch",
      "claim-private-universal-host-package",
      "claim-signed-notarised-public-release",
    ],
  });

export const productShortAnswer = productSectionSchema.parse({
  eyebrow: "The short answer",
  title: "One native control plane, with clear network boundaries",
  copy: [
    {
      text: "The SwiftUI app orchestrates pinned boot services from the Mac host for separate BIOS or UEFI x86 PC clients; it is not iPXE, and your router continues to issue DHCP leases.",
      claimIds: [
        "claim-swift-native-control-plane",
        "claim-native-macos-app",
        "claim-mac-host-x86-client-boundary",
        "claim-proxydhcp-router-authority",
        "claim-state-separation",
      ],
    },
  ],
});

export const productEvidenceRibbon = z.array(claimBoundCopySchema).parse([
  {
    text: "Private R0 build · arm64 + x86_64 binaries",
    claimIds: ["claim-private-universal-host-package"],
  },
  {
    text: "Qualified · Ubuntu 24.04.4 Desktop amd64 · QEMU UEFI",
    claimIds: ["claim-ubuntu-q1-qualified"],
  },
  {
    text: "Qualified · Windows 11 IoT Enterprise LTSC 2024 x64 · protected SMB · QEMU UEFI",
    claimIds: ["claim-windows-q2-qualified", "claim-windows-protected-smb-qualified"],
  },
  {
    text: "Open · physical clients · Secure Boot · public release",
    claimIds: [
      "claim-physical-client-qualified",
      "claim-secure-boot-qualified",
      "claim-signed-notarised-public-release",
    ],
  },
]);

export const productSituations = z
  .array(
    z.strictObject({
      id: z.string().regex(/^situation-[a-z0-9]+(?:-[a-z0-9]+)*$/),
      title: nonEmptyStringSchema,
      situation: nonEmptyStringSchema,
      productResponse: nonEmptyStringSchema,
      claimIds: z.array(claimIdSchema).min(1),
    }),
  )
  .parse([
    {
      id: "situation-review-source-media",
      title: "Turn source media into an explicit boot plan",
      situation:
        "Classify the source, preserve its provenance, prepare managed material and select a boot profile before anything is served.",
      productResponse: "Discovery alone never publishes a source.",
      claimIds: [
        "claim-discovery-is-not-admission",
        "claim-managed-preparation",
        "claim-boot-profile-control",
      ],
    },
    {
      id: "situation-prepare-without-overwrite",
      title: "Keep network authority where it belongs",
      situation: "The router keeps DHCP lease authority.",
      productResponse:
        "IPXEase binds the chosen interface and supplies only the boot metadata and delivery services needed for the session.",
      claimIds: ["claim-proxydhcp-router-authority", "claim-explicit-service-control"],
    },
    {
      id: "situation-publish-bounded-choice",
      title: "Seal eligible choices before Start",
      situation:
        "One active generation can hold several firmware-bounded profile or image entries.",
      productResponse:
        "A matching x86 client selects from its menu branch; desired profile edits require a new atomic publication.",
      claimIds: [
        "claim-immutable-active-menu",
        "claim-multi-entry-active-generation",
        "claim-mac-host-x86-client-boundary",
      ],
    },
    {
      id: "situation-reuse-prepared-material",
      title: "Reuse current prepared material",
      situation:
        "Prepared material and its reviewed profile remain current for a later publication.",
      productResponse:
        "They can be published again without rewriting the installer to removable media.",
      claimIds: ["claim-managed-media-profile-reuse"],
    },
    {
      id: "situation-follow-evidence",
      title: "See what happened at every handoff",
      situation: "Discovery, iPXE, transfer, setup and outcome remain separate evidence states.",
      productResponse: "Missing evidence stays unknown; it is never promoted to success.",
      claimIds: ["claim-current-evidence-only", "claim-unqualified-paths-fail-closed"],
    },
  ]);

export type ProductFeatureTruth = z.infer<typeof productFeatureTruthSchema>;

export const productFeatureTruth = z.array(productFeatureTruthSchema).parse([
  {
    id: "feature-swift-native-control-plane",
    label: "A Swift-native control plane",
    body: "The macOS app and its control-plane service executables are implemented in Swift, with the app interface built in SwiftUI.",
    boundary:
      "Pinned data-plane components still perform their own protocol work; the app is not iPXE and the Mac is not the PXE client.",
    claimIds: ["claim-swift-native-control-plane"],
  },
  {
    id: "feature-boot-profiles",
    label: "Boot profiles",
    body: "A boot profile keeps the selected source, firmware path, managed material, delivery policy and attended or unattended setup choices together.",
    boundary:
      "It is configuration, not proof that an unqualified client will install successfully.",
    claimIds: ["claim-boot-profile-control"],
  },
  {
    id: "feature-signed-recipe-packs",
    label: "Signed recipe packs",
    body: "A recipe pack declares its source and release range, firmware policy, required boot files, typed boot arguments, delivery strategy and bounded preparation rules. Packs are signed, declarative and versioned; IPXEase verifies canonical content, signer trust and immutable versions before activation, with rollback to a previously trusted version.",
    boundary: "A valid pack does not qualify a client route.",
    claimIds: ["claim-recipe-pack-trust-boundary"],
  },
  {
    id: "feature-sealed-menu-generation",
    label: "Several choices in one sealed generation",
    body: "A publication can seal several eligible profile or image entries into firmware-bounded BIOS or UEFI menu branches.",
    boundary:
      "That proves multi-entry publication, not simultaneous-client behaviour or fleet throughput.",
    claimIds: ["claim-multi-entry-active-generation", "claim-multi-client-qualified"],
  },
  {
    id: "feature-reuse-prepared-material",
    label: "Reuse prepared material and profiles",
    body: "While source identity and readiness remain current, managed material and a reviewed profile can be used for a later publication without rewriting the same installer to removable media.",
    boundary: "Reuse still depends on current source identity, readiness and a reviewed profile.",
    claimIds: ["claim-managed-media-profile-reuse", "claim-multi-client-qualified"],
  },
  {
    id: "feature-attended-unattended-windows",
    label: "Attended or unattended Windows setup",
    body: "For the qualified Windows route, choose attended setup or a generated unattended answer file. Both modes passed the retained protected-SMB QEMU UEFI qualification for the named Windows 11 image.",
    boundary:
      "The retained qualification is the exact Windows 11 IoT Enterprise LTSC 2024 QEMU UEFI route.",
    claimIds: ["claim-windows-q2-qualified"],
  },
  {
    id: "feature-protected-smb-delivery",
    label: "Protected SMB delivery",
    body: "For an admitted Windows session, setup media is exposed through authenticated SMB 2/3 with read-only access, no guest access, a one-time credential, per-session access control, signing and encryption.",
    boundary:
      "The retained qualification covers the reviewed host-only QEMU topology, not every network.",
    claimIds: ["claim-windows-protected-smb-qualified"],
  },
  {
    id: "feature-windows-requirement-overrides",
    label: "Windows Setup requirement overrides",
    body: "Optional overrides can bypass Windows Setup checks for TPM, Secure Boot, RAM, storage and CPU.",
    boundary:
      "Enabling one weakens a setup guardrail; it does not prove installation success, hardware compatibility or support. These settings bypass Windows Setup eligibility checks; they do not enable firmware Secure Boot or make Secure Boot supported.",
    claimIds: ["claim-windows-setup-overrides", "claim-secure-boot-qualified"],
  },
  {
    id: "feature-local-administrator",
    label: "Create a local administrator",
    body: "Unattended setup can create a named local account in the Administrators group.",
    boundary: "Those credentials are separate from the temporary SMB delivery credential.",
    claimIds: ["claim-windows-local-administrator-account"],
  },
  {
    id: "feature-windows-driver-sources",
    label: "Bring your own Windows driver sources",
    body: "IPXEase can catalogue Windows driver sources and bind that inventory to a boot profile.",
    boundary:
      "Automatic extraction, injection and publication are not yet a qualified driver-delivery claim.",
    claimIds: ["claim-windows-driver-source-inventory", "claim-windows-driver-delivery-qualified"],
  },
]);

export const productControlBoundaries = z
  .array(
    z.strictObject({
      owner: z.enum(["ipxease", "router", "silent-never"]),
      label: nonEmptyStringSchema,
      facts: z.array(claimBoundCopySchema).min(1),
    }),
  )
  .parse([
    {
      owner: "ipxease",
      label: "IPXEase controls",
      facts: [
        {
          text: "Classification, managed preparation and the selected boot profile on the Mac host.",
          claimIds: [
            "claim-mac-host-x86-client-boundary",
            "claim-managed-preparation",
            "claim-boot-profile-control",
          ],
        },
        {
          text: "ProxyDHCP boot metadata and the admitted delivery services for each session.",
          claimIds: ["claim-proxydhcp-router-authority", "claim-explicit-service-control"],
        },
        {
          text: "Explicit preflight, Start, Stop, cleanup and reconciliation.",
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
      label: "IPXEase does not infer",
      facts: [
        {
          text: "A detected source is not automatically admitted or published.",
          claimIds: ["claim-discovery-is-not-admission"],
        },
        {
          text: "Missing client evidence is not promoted to success.",
          claimIds: ["claim-current-evidence-only", "claim-state-separation"],
        },
        {
          text: "Universal binary slices are not Intel-host acceptance or public availability.",
          claimIds: ["claim-private-universal-host-package", "claim-exact-macos-release-support"],
        },
      ],
    },
  ]);

export const productCapabilityIndex = z
  .array(
    z.strictObject({
      order: z.number().int().positive(),
      label: nonEmptyStringSchema,
      claimId: claimIdSchema,
      routeId: routeIdSchema,
    }),
  )
  .parse([
    {
      order: 1,
      label: "Native Mac control room",
      claimId: "claim-native-macos-app",
      routeId: "product",
    },
    {
      order: 2,
      label: "Mac host and x86 PC clients",
      claimId: "claim-mac-host-x86-client-boundary",
      routeId: "product",
    },
    {
      order: 3,
      label: "Router-owned DHCP leases",
      claimId: "claim-proxydhcp-router-authority",
      routeId: "product",
    },
    {
      order: 4,
      label: "Explicit Start, Stop and cleanup",
      claimId: "claim-explicit-service-control",
      routeId: "product",
    },
    {
      order: 5,
      label: "Discovery separated from admission",
      claimId: "claim-discovery-is-not-admission",
      routeId: "product",
    },
    {
      order: 6,
      label: "Managed preparation",
      claimId: "claim-managed-preparation",
      routeId: "product",
    },
    {
      order: 7,
      label: "Boot profiles",
      claimId: "claim-boot-profile-control",
      routeId: "product",
    },
    {
      order: 8,
      label: "Signed recipe packs",
      claimId: "claim-recipe-pack-trust-boundary",
      routeId: "product",
    },
    {
      order: 9,
      label: "Current evidence only",
      claimId: "claim-current-evidence-only",
      routeId: "product",
    },
    {
      order: 10,
      label: "Unqualified paths fail closed",
      claimId: "claim-unqualified-paths-fail-closed",
      routeId: "product",
    },
    {
      order: 11,
      label: "Swift-native control plane",
      claimId: "claim-swift-native-control-plane",
      routeId: "product",
    },
    {
      order: 12,
      label: "Several entries in one sealed generation",
      claimId: "claim-multi-entry-active-generation",
      routeId: "product",
    },
    {
      order: 13,
      label: "Reusable prepared material and profiles",
      claimId: "claim-managed-media-profile-reuse",
      routeId: "product",
    },
  ]);

export function selectProductCapabilities(at: Date = new Date()): PublicProductClaim[] {
  return productCapabilityIndex.map((item) => selectVerifiedClaim(item.claimId, item.routeId, at));
}

export const productRequirements = z
  .strictObject({
    heading: nonEmptyStringSchema,
    facts: z.array(claimBoundCopySchema).min(1),
  })
  .parse({
    heading: "What has been proven",
    facts: [
      {
        text: "Current retained client qualification is limited to Ubuntu 24.04.4 Desktop amd64 and Windows 11 IoT Enterprise LTSC 2024 x64, build 26100.1742, image index 2, each through its reviewed QEMU UEFI route.",
        claimIds: ["claim-ubuntu-q1-qualified", "claim-windows-q2-qualified"],
      },
      {
        text: "Debian, Fedora, Arch and derivatives are detection-only. Physical PCs, broader Linux and legacy BIOS remain unqualified.",
        claimIds: [
          "claim-broader-linux-qualified",
          "claim-physical-client-qualified",
          "claim-legacy-bios-qualified",
        ],
      },
      {
        text: "The private app/helper package contains arm64 and x86_64 slices, but that build identity does not establish Intel-host acceptance or an exact public macOS support range.",
        claimIds: ["claim-private-universal-host-package", "claim-exact-macos-release-support"],
      },
      {
        text: "The network keeps an existing router or equivalent service as DHCP lease authority.",
        claimIds: ["claim-proxydhcp-router-authority"],
      },
    ],
  });

export const productLimitationsAndRecovery = z
  .array(
    z.strictObject({
      id: z.string().regex(/^limitation-[a-z0-9]+(?:-[a-z0-9]+)*$/),
      title: nonEmptyStringSchema,
      limitation: nonEmptyStringSchema,
      nextAction: nonEmptyStringSchema,
      nextRouteId: routeIdSchema,
      claimIds: z.array(claimIdSchema).min(1),
    }),
  )
  .parse([
    {
      id: "limitation-no-public-release",
      title: "No public release",
      limitation:
        "The private Build 97 app/helper package is ad-hoc signed. No signed and notarised public artifact is approved for download.",
      nextAction: "Read the current release status and evidence requirements.",
      nextRouteId: "download",
      claimIds: [
        "claim-private-universal-host-package",
        "claim-release-brand-identity",
        "claim-public-download-available",
        "claim-signed-notarised-public-release",
      ],
    },
    {
      id: "limitation-client-qualification",
      title: "Qualification is exact",
      limitation:
        "Only the named Ubuntu and Windows QEMU UEFI routes are qualified. Physical clients, broader Linux, legacy BIOS and broad automation remain open.",
      nextAction: "Check approved release notes for current limitations when a release exists.",
      nextRouteId: "release-notes",
      claimIds: [
        "claim-broad-client-compatibility",
        "claim-broader-linux-qualified",
        "claim-physical-client-qualified",
        "claim-legacy-bios-qualified",
        "claim-automated-install-qualified",
      ],
    },
    {
      id: "limitation-secure-boot",
      title: "Secure Boot — Staged / Action Required",
      limitation:
        "Trust-path staging and negative controls exist, but the required positive Ubuntu route did not reach the graphical entrypoint. Secure Boot remains unsupported for production.",
      nextAction: "Keep Secure Boot paths blocked until a reviewed positive qualification passes.",
      nextRouteId: "security",
      claimIds: ["claim-secure-boot-qualified"],
    },
    {
      id: "limitation-multi-client",
      title: "Multi-entry is not multi-client qualification",
      limitation:
        "A sealed generation can contain several eligible menu entries, but retained evidence does not cover simultaneous clients, fleet scale or one profile across multiple admitted clients.",
      nextAction: "Treat each protected Windows SMB delivery session as client-bound.",
      nextRouteId: "workflow",
      claimIds: ["claim-multi-entry-active-generation", "claim-multi-client-qualified"],
    },
    {
      id: "limitation-driver-delivery",
      title: "Driver inventory is not driver delivery",
      limitation:
        "Driver-source inventory and profile binding exist; automatic extraction, injection and publication remain unqualified.",
      nextAction: "Treat driver sources as inventory until a reviewed delivery path is qualified.",
      nextRouteId: "support",
      claimIds: [
        "claim-windows-driver-source-inventory",
        "claim-windows-driver-delivery-qualified",
      ],
    },
    {
      id: "limitation-no-mac-client",
      title: "The Mac is the host, not a PXE client",
      limitation:
        "IPXEase does not claim macOS as a PXE client. No reviewed current contract supports Mac-to-Mac network boot.",
      nextAction: "Use the reviewed Mac-host and x86-PC-client architecture boundary.",
      nextRouteId: "workflow",
      claimIds: ["claim-mac-host-x86-client-boundary", "claim-macos-pxe-client-qualified"],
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
    z.strictObject({
      id: faqIdSchema,
      question: nonEmptyStringSchema,
      answer: nonEmptyStringSchema,
      claimIds: z.array(claimIdSchema).min(1),
      nextRouteId: routeIdSchema.nullable(),
    }),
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
        "Retained qualification covers Ubuntu 24.04.4 Desktop amd64 and Windows 11 IoT Enterprise LTSC 2024 x64 through reviewed QEMU UEFI routes. Other Linux families are detection-only; physical clients, legacy BIOS and Secure Boot remain open.",
      claimIds: [
        "claim-ubuntu-q1-qualified",
        "claim-windows-q2-qualified",
        "claim-broader-linux-qualified",
        "claim-physical-client-qualified",
        "claim-legacy-bios-qualified",
        "claim-secure-boot-qualified",
      ],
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
      id: "faq-product-multi-client",
      question: "Can several clients use one profile at the same time?",
      answer:
        "That is not qualified. One active generation can hold several eligible menu entries, but simultaneous clients, fleet scale and one profile across multiple admitted clients remain outside retained evidence.",
      claimIds: ["claim-multi-entry-active-generation", "claim-multi-client-qualified"],
      nextRouteId: "workflow",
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
    "claim-multi-client-qualified",
    "claim-broader-linux-qualified",
    "claim-legacy-bios-qualified",
    "claim-windows-driver-delivery-qualified",
    "claim-physical-client-qualified",
    "claim-macos-pxe-client-qualified",
    "claim-secure-boot-qualified",
    "claim-automated-install-qualified",
  ].map((claimId) => selectClaimDisclosure(claimId, "product", at));
}

export const productClaimReferences = [
  ...productStatement.claimIds,
  ...productShortAnswer.copy.flatMap((item) => item.claimIds),
  ...productEvidenceRibbon.flatMap((item) => item.claimIds),
  ...productSituations.flatMap((item) => item.claimIds),
  ...productFeatureTruth.flatMap((item) => item.claimIds),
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
