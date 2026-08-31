import { z } from "zod";

// cspell:ignore IPXE LTSC PXEASE SwiftUI

import { routeIdSchema, type RouteId } from "./route-ids";
import { getRouteByPath } from "./routes";
import {
  claimIdSchema,
  evidenceIdSchema,
  httpsUrlSchema,
  isExpired,
  isoDateTimeSchema,
  nonEmptyStringSchema,
  repositoryPathSchema,
} from "./schema";

export const claimStatusSchema = z.enum(["verified", "planned", "unavailable"]);
export const claimDisclosureSchema = z.enum([
  "capability",
  "commercial-decision",
  "limitation",
  "roadmap",
]);

const evidenceLocationSchema = z.discriminatedUnion("kind", [
  z.strictObject({
    kind: z.literal("repository"),
    path: repositoryPathSchema,
  }),
  z.strictObject({
    kind: z.literal("official-web"),
    url: httpsUrlSchema,
  }),
]);

export const evidenceRecordSchema = z.strictObject({
  id: evidenceIdSchema,
  title: nonEmptyStringSchema,
  authority: z.enum(["planning-contract", "native-evidence", "official-guidance"]),
  location: evidenceLocationSchema,
  sourceRevision: nonEmptyStringSchema.nullable(),
  observedAt: isoDateTimeSchema,
  reviewedAt: isoDateTimeSchema,
  expiresAt: isoDateTimeSchema,
  summary: nonEmptyStringSchema,
});

export type EvidenceRecord = z.infer<typeof evidenceRecordSchema>;

const reviewerSchema = z.strictObject({
  name: nonEmptyStringSchema,
  role: nonEmptyStringSchema,
});

export const productClaimSchema = z
  .strictObject({
    id: claimIdSchema,
    short: nonEmptyStringSchema,
    detail: nonEmptyStringSchema,
    status: claimStatusSchema,
    disclosure: claimDisclosureSchema,
    evidenceIds: z.array(evidenceIdSchema).min(1),
    nativeVersion: nonEmptyStringSchema.nullable(),
    reviewedAt: isoDateTimeSchema,
    reviewer: reviewerSchema,
    expiresAt: isoDateTimeSchema,
    allowedRoutes: z.array(routeIdSchema).min(1),
  })
  .superRefine((claim, context) => {
    if (claim.status === "verified" && claim.disclosure === "limitation") {
      context.addIssue({
        code: "custom",
        message: "Verified claims cannot use the limitation disclosure",
        path: ["disclosure"],
      });
    }
    if (claim.status !== "verified" && claim.disclosure === "capability") {
      context.addIssue({
        code: "custom",
        message: "Only verified claims can be exposed as capabilities",
        path: ["disclosure"],
      });
    }
  });

export type ProductClaim = z.infer<typeof productClaimSchema>;

const CONTENT_REVIEW = {
  reviewedAt: "2026-08-29T12:00:00+01:00",
  reviewer: {
    name: "Terry",
    role: "IPXEase product owner",
  },
  expiresAt: "2026-09-29T23:59:59+01:00",
} as const;

const CURRENT_NATIVE_REVIEW = {
  reviewedAt: "2026-08-30T12:00:00+01:00",
  reviewer: {
    name: "Terry",
    role: "IPXEase product owner",
  },
  expiresAt: "2026-09-30T23:59:59+01:00",
} as const;

export const evidenceRecords = z.array(evidenceRecordSchema).parse([
  {
    id: "evidence-owner-brand-name",
    title: "Owner product-name decision",
    authority: "planning-contract",
    location: {
      kind: "repository",
      path: "PXEase-Website/content/decisions/2026-08-29-product-name.md",
    },
    sourceRevision: null,
    observedAt: "2026-08-29T14:00:00+01:00",
    reviewedAt: CONTENT_REVIEW.reviewedAt,
    expiresAt: CONTENT_REVIEW.expiresAt,
    summary: "Records the owner override naming the product and app IPXEase.",
  },
  {
    id: "evidence-website-product-contract",
    title: "Website north star and product contract",
    authority: "planning-contract",
    location: {
      kind: "repository",
      path: "PXEase-Website/docs/00-NORTH-STAR-AND-PRODUCT-CONTRACT.md",
    },
    sourceRevision: "275b000c155a097966ef8503d9f633d9c84f308a",
    observedAt: "2026-08-29T09:00:00+01:00",
    reviewedAt: CONTENT_REVIEW.reviewedAt,
    expiresAt: CONTENT_REVIEW.expiresAt,
    summary:
      "Settles product naming, native scope, authority, state, safety, and release-state rules.",
  },
  {
    id: "evidence-website-routes-pricing-claims",
    title: "Website routes, pricing, and claims contract",
    authority: "planning-contract",
    location: {
      kind: "repository",
      path: "PXEase-Website/docs/03-ROUTES-CONTENT-PRICING-AND-CLAIMS.md",
    },
    sourceRevision: "275b000c155a097966ef8503d9f633d9c84f308a",
    observedAt: "2026-08-29T09:00:00+01:00",
    reviewedAt: CONTENT_REVIEW.reviewedAt,
    expiresAt: CONTENT_REVIEW.expiresAt,
    summary:
      "Records route coverage, launch prices, exact proposed rights, and claim publication rules.",
  },
  {
    id: "evidence-website-commerce-contract",
    title: "Website commerce, licensing, and downloads contract",
    authority: "planning-contract",
    location: {
      kind: "repository",
      path: "PXEase-Website/docs/06-COMMERCE-LICENSING-AND-DOWNLOADS.md",
    },
    sourceRevision: "275b000c155a097966ef8503d9f633d9c84f308a",
    observedAt: "2026-08-29T09:00:00+01:00",
    reviewedAt: CONTENT_REVIEW.reviewedAt,
    expiresAt: CONTENT_REVIEW.expiresAt,
    summary: "Records the owner-approved offer recommendation and commerce availability gates.",
  },
  {
    id: "evidence-native-consolidated-status",
    title: "Canonical native project status and handoff",
    authority: "native-evidence",
    location: {
      kind: "repository",
      // cspell:disable-next-line
      path: "Docs/PXEASE_COMPLETE_PROJECT_STATUS_AND_NEXT_CHAT_HANDOFF_2026-08-11.md",
    },
    sourceRevision: "abe3c5a0acf78c8d70aa65245ca3f268ee0a8e03",
    observedAt: "2026-08-11T23:59:59+01:00",
    reviewedAt: CONTENT_REVIEW.reviewedAt,
    expiresAt: CONTENT_REVIEW.expiresAt,
    summary: "Separates implemented local foundations from qualified client and release outcomes.",
  },
  {
    id: "evidence-native-architecture",
    title: "Native architecture and trust boundaries",
    authority: "native-evidence",
    location: {
      kind: "repository",
      path: "Docs/Architecture.md",
    },
    sourceRevision: "275b000c155a097966ef8503d9f633d9c84f308a",
    observedAt: "2026-08-29T09:00:00+01:00",
    reviewedAt: CONTENT_REVIEW.reviewedAt,
    expiresAt: CONTENT_REVIEW.expiresAt,
    summary:
      "Defines ProxyDHCP, explicit listener start, preparation, immutable publication, and fail-closed qualification.",
  },
  {
    id: "evidence-native-known-limitations",
    title: "Native known limitations",
    authority: "native-evidence",
    location: {
      kind: "repository",
      path: "Docs/KNOWN_LIMITATIONS_2026-08-09.md",
    },
    sourceRevision: "275b000c155a097966ef8503d9f633d9c84f308a",
    observedAt: "2026-08-10T23:59:59+01:00",
    reviewedAt: CONTENT_REVIEW.reviewedAt,
    expiresAt: CONTENT_REVIEW.expiresAt,
    summary:
      "Records unqualified client families, Secure Boot, distribution, automation, and release boundaries.",
  },
  {
    id: "evidence-native-release-checkpoint",
    title: "Native development validation checkpoint",
    authority: "native-evidence",
    location: {
      kind: "repository",
      path: "Docs/RELEASE_NOTES_2026-08-09.md",
    },
    sourceRevision: "275b000c155a097966ef8503d9f633d9c84f308a",
    observedAt: "2026-08-10T23:59:59+01:00",
    reviewedAt: CONTENT_REVIEW.reviewedAt,
    expiresAt: CONTENT_REVIEW.expiresAt,
    summary: "Labels the native checkpoint as development evidence rather than a public release.",
  },
  {
    id: "evidence-native-windows-q2-build91",
    title: "Protected Windows SMB Build 91 handoff",
    authority: "native-evidence",
    location: {
      kind: "repository",
      path: "Docs/PXE_Q2_WINDOWS_SMB_HANDOFF_2026-08-29.md",
    },
    sourceRevision: "d3bb0bbc91ccdfda3f4c006ed1bba04b4beadd34",
    observedAt: "2026-08-29T06:38:58+01:00",
    reviewedAt: CONTENT_REVIEW.reviewedAt,
    expiresAt: CONTENT_REVIEW.expiresAt,
    summary:
      "Records a real attended Windows Setup path that still failed at the media-layout boundary; Q2 remains open.",
  },
  {
    id: "evidence-native-current-readme",
    title: "Current native product and qualification summary",
    authority: "native-evidence",
    location: {
      kind: "repository",
      path: "README.md",
    },
    sourceRevision: "2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    observedAt: "2026-08-30T10:00:00+01:00",
    reviewedAt: CURRENT_NATIVE_REVIEW.reviewedAt,
    expiresAt: CURRENT_NATIVE_REVIEW.expiresAt,
    summary:
      "Defines the Mac host and x86 PC client boundary, router DHCP authority, current Q1/Q2 status, and private universal package boundary.",
  },
  {
    id: "evidence-native-current-architecture",
    title: "Current native architecture and trust boundaries",
    authority: "native-evidence",
    location: {
      kind: "repository",
      path: "Docs/Architecture.md",
    },
    sourceRevision: "2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    observedAt: "2026-08-30T10:00:00+01:00",
    reviewedAt: CURRENT_NATIVE_REVIEW.reviewedAt,
    expiresAt: CURRENT_NATIVE_REVIEW.expiresAt,
    summary:
      "Defines source classification, managed preparation, immutable publication, explicit service lifecycle, and evidence-separated client outcomes.",
  },
  {
    id: "evidence-native-q1-q2-completion",
    title: "Retained Q1 Linux and Q2 Windows completion record",
    authority: "native-evidence",
    location: {
      kind: "repository",
      path: "Docs/PXEASE_R0_Q1_Q2_COMPLETION_2026-08-29.md",
    },
    sourceRevision: "2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    observedAt: "2026-08-29T23:59:59+01:00",
    reviewedAt: CURRENT_NATIVE_REVIEW.reviewedAt,
    expiresAt: CURRENT_NATIVE_REVIEW.expiresAt,
    summary:
      "Records retained attended and unattended PASS results for the exact Ubuntu QEMU UEFI and protected-SMB Windows QEMU UEFI routes.",
  },
  {
    id: "evidence-native-supported-image-matrix",
    title: "Current supported image matrix",
    authority: "native-evidence",
    location: {
      kind: "repository",
      path: "Docs/SUPPORTED_IMAGE_MATRIX_2026-08-29.md",
    },
    sourceRevision: "2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    observedAt: "2026-08-29T23:59:59+01:00",
    reviewedAt: CURRENT_NATIVE_REVIEW.reviewedAt,
    expiresAt: CURRENT_NATIVE_REVIEW.expiresAt,
    summary:
      "Names the exact qualified Ubuntu and Windows routes and keeps other Linux families, legacy BIOS, and Secure Boot outside those claims.",
  },
  {
    id: "evidence-native-current-known-limitations",
    title: "Current native known limitations",
    authority: "native-evidence",
    location: {
      kind: "repository",
      path: "Docs/KNOWN_LIMITATIONS_2026-08-29.md",
    },
    sourceRevision: "2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    observedAt: "2026-08-29T23:59:59+01:00",
    reviewedAt: CURRENT_NATIVE_REVIEW.reviewedAt,
    expiresAt: CURRENT_NATIVE_REVIEW.expiresAt,
    summary:
      "Keeps physical clients, broader client routes, Secure Boot, and public distribution explicitly open.",
  },
  {
    id: "evidence-native-build97-private-package",
    title: "Build 97 private universal package record",
    authority: "native-evidence",
    location: {
      kind: "repository",
      path: "Docs/validation/BUILD97_POST_Q2_STARTUP_HARDENING_2026-08-29.md",
    },
    sourceRevision: "2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    observedAt: "2026-08-29T23:59:59+01:00",
    reviewedAt: CURRENT_NATIVE_REVIEW.reviewedAt,
    expiresAt: CURRENT_NATIVE_REVIEW.expiresAt,
    summary:
      "Records arm64 and x86_64 app/helper slices in the private ad-hoc Build 97 package without qualifying Intel hosts or public release gates.",
  },
  {
    id: "evidence-native-recipe-pack-trust",
    title: "Recipe-pack trust and lifecycle result",
    authority: "native-evidence",
    location: {
      kind: "repository",
      path: "Docs/validation/PASS08_RECIPE_PACK_TRUST_RESULT_2026-08-30.md",
    },
    sourceRevision: "2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    observedAt: "2026-08-30T10:00:00+01:00",
    reviewedAt: CURRENT_NATIVE_REVIEW.reviewedAt,
    expiresAt: CURRENT_NATIVE_REVIEW.expiresAt,
    summary:
      "Passes the signed canonical recipe-pack trust, immutable-version activation, rollback, and fail-closed lifecycle boundary without qualifying a client route.",
  },
  {
    id: "evidence-native-secure-boot-matrix",
    title: "Secure Boot matrix operation result",
    authority: "native-evidence",
    location: {
      kind: "repository",
      path: "Docs/validation/PASS08_SECURE_BOOT_MATRIX_OPERATION_2026-08-30.md",
    },
    sourceRevision: "2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    observedAt: "2026-08-30T10:00:00+01:00",
    reviewedAt: CURRENT_NATIVE_REVIEW.reviewedAt,
    expiresAt: CURRENT_NATIVE_REVIEW.expiresAt,
    summary:
      "Records staged trust-path controls but leaves Secure Boot OPEN and fail-closed unsupported for production after the positive route missed the required graphical entrypoint.",
  },
  {
    id: "evidence-native-service-control",
    title: "Native service lifecycle implementation",
    authority: "native-evidence",
    location: {
      kind: "repository",
      path: "Sources/PXEServiceKit/PXEServiceCoordinator.swift",
    },
    sourceRevision: "2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    observedAt: "2026-08-30T10:00:00+01:00",
    reviewedAt: CURRENT_NATIVE_REVIEW.reviewedAt,
    expiresAt: CURRENT_NATIVE_REVIEW.expiresAt,
    summary:
      "Implements explicit preflight, Start, Stop, listener cleanup, admitted-session cleanup, and state reconciliation.",
  },
  {
    id: "evidence-native-boot-profile-model",
    title: "Native boot-profile and client-session model",
    authority: "native-evidence",
    location: {
      kind: "repository",
      path: "Sources/PXECore/DomainModels.swift",
    },
    sourceRevision: "2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    observedAt: "2026-08-30T10:00:00+01:00",
    reviewedAt: CURRENT_NATIVE_REVIEW.reviewedAt,
    expiresAt: CURRENT_NATIVE_REVIEW.expiresAt,
    summary:
      "Defines boot profiles, firmware and install modes, protected media policy, and evidence-separated client-session stages.",
  },
  {
    id: "evidence-native-recipe-pack-model",
    title: "Native recipe-pack verification model",
    authority: "native-evidence",
    location: {
      kind: "repository",
      path: "Sources/PXECore/RecipePacks.swift",
    },
    sourceRevision: "2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    observedAt: "2026-08-30T10:00:00+01:00",
    reviewedAt: CURRENT_NATIVE_REVIEW.reviewedAt,
    expiresAt: CURRENT_NATIVE_REVIEW.expiresAt,
    summary:
      "Implements signature, canonical-content, signer-trust, immutable-version, activation, and rollback validation for declarative recipe packs.",
  },
  {
    id: "evidence-native-windows-smb-admission",
    title: "Protected Windows SMB session admission",
    authority: "native-evidence",
    location: {
      kind: "repository",
      path: "Sources/PXEServiceKit/WindowsSMBSessionAdmission.swift",
    },
    sourceRevision: "2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    observedAt: "2026-08-30T10:00:00+01:00",
    reviewedAt: CURRENT_NATIVE_REVIEW.reviewedAt,
    expiresAt: CURRENT_NATIVE_REVIEW.expiresAt,
    summary:
      "Requires authenticated SMB 2/3, read-only access, no guest access, one-time credentials, per-session controls, signing, and encryption.",
  },
  {
    id: "evidence-native-windows-unattended-model",
    title: "Windows unattended configuration model",
    authority: "native-evidence",
    location: {
      kind: "repository",
      path: "Sources/PXECore/UnattendedInstallModels.swift",
    },
    sourceRevision: "2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    observedAt: "2026-08-30T10:00:00+01:00",
    reviewedAt: CURRENT_NATIVE_REVIEW.reviewedAt,
    expiresAt: CURRENT_NATIVE_REVIEW.expiresAt,
    summary:
      "Defines Windows Setup requirement overrides and separate local-account configuration for unattended setup.",
  },
  {
    id: "evidence-native-windows-unattended-serializer",
    title: "Windows unattended payload serializer",
    authority: "native-evidence",
    location: {
      kind: "repository",
      path: "Sources/PXEServiceKit/UnattendedPayloadSerializer.swift",
    },
    sourceRevision: "2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    observedAt: "2026-08-30T10:00:00+01:00",
    reviewedAt: CURRENT_NATIVE_REVIEW.reviewedAt,
    expiresAt: CURRENT_NATIVE_REVIEW.expiresAt,
    summary:
      "Serializes optional TPM, Secure Boot, RAM, storage and CPU eligibility-check bypasses and local Administrators-group account creation.",
  },
  {
    id: "evidence-native-driver-catalog-model",
    title: "Windows driver-source catalogue model",
    authority: "native-evidence",
    location: {
      kind: "repository",
      path: "Sources/PXECore/CatalogMetadataModels.swift",
    },
    sourceRevision: "2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    observedAt: "2026-08-30T10:00:00+01:00",
    reviewedAt: CURRENT_NATIVE_REVIEW.reviewedAt,
    expiresAt: CURRENT_NATIVE_REVIEW.expiresAt,
    summary:
      "Implements driver-source inventory and profile binding while explicitly withholding extraction, injection, and publication authority.",
  },
  {
    id: "evidence-native-swift-package-graph",
    title: "Native Swift package graph",
    authority: "native-evidence",
    location: {
      kind: "repository",
      path: "Package.swift",
    },
    sourceRevision: "2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    observedAt: "2026-08-30T10:00:00+01:00",
    reviewedAt: CURRENT_NATIVE_REVIEW.reviewedAt,
    expiresAt: CURRENT_NATIVE_REVIEW.expiresAt,
    summary:
      "Defines the Swift app, helper, service, and supporting targets together with their pinned non-Swift runtime dependencies.",
  },
  {
    id: "evidence-native-swiftui-app-entrypoint",
    title: "Native SwiftUI app entry point",
    authority: "native-evidence",
    location: {
      kind: "repository",
      path: "Sources/PXEStudioApp/PXEaseApp.swift",
    },
    sourceRevision: "2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    observedAt: "2026-08-30T10:00:00+01:00",
    reviewedAt: CURRENT_NATIVE_REVIEW.reviewedAt,
    expiresAt: CURRENT_NATIVE_REVIEW.expiresAt,
    summary:
      "Implements the native macOS application entry point and primary interface composition in SwiftUI.",
  },
  {
    id: "evidence-native-runner-surface",
    title: "Native runner control surface",
    authority: "native-evidence",
    location: {
      kind: "repository",
      path: "Sources/PXEServiceKit/RunnerSurface.swift",
    },
    sourceRevision: "2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    observedAt: "2026-08-30T10:00:00+01:00",
    reviewedAt: CURRENT_NATIVE_REVIEW.reviewedAt,
    expiresAt: CURRENT_NATIVE_REVIEW.expiresAt,
    summary:
      "Defines the Swift control surface that orchestrates pinned boot-service processes without making the app itself iPXE.",
  },
  {
    id: "evidence-native-boot-publication",
    title: "Immutable boot-generation publication",
    authority: "native-evidence",
    location: {
      kind: "repository",
      path: "Sources/PXEServiceKit/BootScriptPublisher.swift",
    },
    sourceRevision: "2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    observedAt: "2026-08-30T10:00:00+01:00",
    reviewedAt: CURRENT_NATIVE_REVIEW.reviewedAt,
    expiresAt: CURRENT_NATIVE_REVIEW.expiresAt,
    summary:
      "Publishes eligible profile entries into a new immutable generation and activates it through an atomic pointer change.",
  },
  {
    id: "evidence-native-ipxe-menu-renderer",
    title: "Firmware-bounded iPXE menu rendering",
    authority: "native-evidence",
    location: {
      kind: "repository",
      path: "Sources/PXECore/IPXERenderer.swift",
    },
    sourceRevision: "2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    observedAt: "2026-08-30T10:00:00+01:00",
    reviewedAt: CURRENT_NATIVE_REVIEW.reviewedAt,
    expiresAt: CURRENT_NATIVE_REVIEW.expiresAt,
    summary:
      "Renders eligible BIOS or UEFI menu branches from the sealed generation and lets a compatible client choose an entry.",
  },
  {
    id: "evidence-native-windows-session-binding",
    title: "Protected Windows session binding",
    authority: "native-evidence",
    location: {
      kind: "repository",
      path: "Sources/PXEServiceKit/WindowsInstallSessionManager.swift",
    },
    sourceRevision: "2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    observedAt: "2026-08-30T10:00:00+01:00",
    reviewedAt: CURRENT_NATIVE_REVIEW.reviewedAt,
    expiresAt: CURRENT_NATIVE_REVIEW.expiresAt,
    summary:
      "Binds protected Windows delivery material to one admitted client session and rejects cross-client reuse.",
  },
  {
    id: "evidence-native-concurrent-client-open",
    title: "Concurrent-client qualification remains open",
    authority: "native-evidence",
    location: {
      kind: "repository",
      path: "Docs/validation/S19N_LAN_THREAT_GATE_2026-08-11.md",
    },
    sourceRevision: "2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    observedAt: "2026-08-30T10:00:00+01:00",
    reviewedAt: CURRENT_NATIVE_REVIEW.reviewedAt,
    expiresAt: CURRENT_NATIVE_REVIEW.expiresAt,
    summary:
      "Keeps simultaneous-client, physical-scale, and fleet-throughput qualification outside the retained public evidence.",
  },
]);

export const claimRecords = z.array(productClaimSchema).parse([
  {
    id: "claim-native-macos-app",
    short: "A native Mac control room",
    detail:
      "IPXEase is a native Mac control room for preparing, starting, observing, and stopping network-boot sessions.",
    status: "verified",
    disclosure: "capability",
    evidenceIds: [
      "evidence-owner-brand-name",
      "evidence-native-current-readme",
      "evidence-native-current-architecture",
    ],
    nativeVersion: "native source 2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: ["home", "product", "workflow", "release-notes", "release-note", "security"],
  },
  {
    id: "claim-swift-native-control-plane",
    short: "A Swift-native Mac control plane",
    detail:
      "IPXEase's macOS app and control-plane service executables are implemented in Swift, with the app interface built in SwiftUI. The app orchestrates pinned network-boot services; it is not iPXE, and the Mac is the host rather than the PXE client.",
    status: "verified",
    disclosure: "capability",
    evidenceIds: [
      "evidence-native-swift-package-graph",
      "evidence-native-swiftui-app-entrypoint",
      "evidence-native-runner-surface",
    ],
    nativeVersion: "native source 2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: ["home", "product", "workflow", "pricing", "business", "security"],
  },
  {
    id: "claim-mac-host-x86-client-boundary",
    short: "The Mac hosts; x86 PCs boot",
    detail:
      "The Mac hosts the IPXEase control plane, while BIOS or UEFI x86 PCs are the network-boot clients. IPXEase does not claim the Mac as a PXE client.",
    status: "verified",
    disclosure: "capability",
    evidenceIds: ["evidence-native-current-readme", "evidence-native-boot-profile-model"],
    nativeVersion: "native source 2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: ["home", "product", "workflow", "pricing", "business", "security", "support"],
  },
  {
    id: "claim-private-universal-host-package",
    short: "Private R0 binaries contain arm64 and x86_64 slices",
    detail:
      "The private R0 app and helper package contain arm64 and x86_64 slices. Binary architecture is not Intel-host acceptance, and the private ad-hoc package is not an approved public release.",
    status: "verified",
    disclosure: "capability",
    evidenceIds: ["evidence-native-build97-private-package"],
    nativeVersion: "0.1.0 Build 97 private app/helper package",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: [
      "home",
      "product",
      "workflow",
      "download",
      "release-notes",
      "release-note",
      "security",
      "support",
    ],
  },
  {
    id: "claim-proxydhcp-router-authority",
    short: "Your router keeps DHCP authority",
    detail:
      "Your existing router keeps DHCP lease authority. IPXEase uses ProxyDHCP to supply boot metadata.",
    status: "verified",
    disclosure: "capability",
    evidenceIds: ["evidence-native-current-readme", "evidence-native-current-architecture"],
    nativeVersion: "native source 2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: [
      "home",
      "product",
      "workflow",
      "pricing",
      "business",
      "release-notes",
      "release-note",
      "security",
      "support",
    ],
  },
  {
    id: "claim-explicit-service-control",
    short: "Start and Stop are explicit",
    detail:
      "Preflight comes first. Start and Stop are explicit actions, and Stop closes listeners, cleans up admitted sessions, and reconciles service state.",
    status: "verified",
    disclosure: "capability",
    evidenceIds: ["evidence-native-current-architecture", "evidence-native-service-control"],
    nativeVersion: "native source 2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: [
      "home",
      "product",
      "workflow",
      "release-notes",
      "release-note",
      "security",
      "support",
    ],
  },
  {
    id: "claim-state-separation",
    short: "Readiness is not one state",
    detail:
      "IPXEase keeps desired, prepared, published, discovered, transferred, installed, and reconciled states separate.",
    status: "verified",
    disclosure: "capability",
    evidenceIds: ["evidence-native-current-architecture", "evidence-native-boot-profile-model"],
    nativeVersion: "native source 2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: ["home", "product", "workflow", "security", "support"],
  },
  {
    id: "claim-discovery-is-not-admission",
    short: "Discovery does not publish media",
    detail:
      "Folder discovery records observations. Exact media still needs verification, admission, preparation, and qualification.",
    status: "verified",
    disclosure: "capability",
    evidenceIds: ["evidence-native-current-readme", "evidence-native-current-architecture"],
    nativeVersion: "native source 2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: ["home", "product", "workflow"],
  },
  {
    id: "claim-managed-preparation",
    short: "Preparation creates separate authority",
    detail:
      "IPXEase revalidates selected media and creates managed prepared state before any eligible publication path.",
    status: "verified",
    disclosure: "capability",
    evidenceIds: ["evidence-native-current-readme", "evidence-native-current-architecture"],
    nativeVersion: "native source 2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: ["home", "product", "workflow"],
  },
  {
    id: "claim-immutable-active-menu",
    short: "Active and desired menus stay separate",
    detail:
      "The active client menu is an immutable generation and is not reconstructed from mutable desired profiles.",
    status: "verified",
    disclosure: "capability",
    evidenceIds: ["evidence-native-current-architecture", "evidence-native-boot-profile-model"],
    nativeVersion: "native source 2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: ["home", "product", "workflow", "security"],
  },
  {
    id: "claim-multi-entry-active-generation",
    short: "One sealed generation can contain several eligible entries",
    detail:
      "One immutable active generation can contain several eligible, firmware-bounded profile or image entries. A compatible BIOS or UEFI x86 client sees its matching menu branch and selects one entry; desired profile edits become live only through a new atomic publication. Those entries are route alternatives, not simultaneous-client or fleet evidence.",
    status: "verified",
    disclosure: "capability",
    evidenceIds: ["evidence-native-boot-publication", "evidence-native-ipxe-menu-renderer"],
    nativeVersion: "native source 2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: ["home", "product", "workflow"],
  },
  {
    id: "claim-managed-media-profile-reuse",
    short: "Prepared material and profiles can be reused",
    detail:
      "While source identity and readiness remain current, prepared managed material and a reviewed boot profile can be used for a later publication without rewriting the same installer to removable media.",
    status: "verified",
    disclosure: "capability",
    evidenceIds: [
      "evidence-native-current-readme",
      "evidence-native-current-architecture",
      "evidence-native-boot-publication",
    ],
    nativeVersion: "native source 2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: ["home", "product", "workflow"],
  },
  {
    id: "claim-current-evidence-only",
    short: "Stale evidence does not stay green",
    detail: "Only current authoritative evidence may appear healthy, online, ready, or successful.",
    status: "verified",
    disclosure: "capability",
    evidenceIds: ["evidence-website-product-contract", "evidence-native-current-architecture"],
    nativeVersion: "native source 2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: ["home", "product", "workflow", "security", "support"],
  },
  {
    id: "claim-user-media-preserved",
    short: "Discovery never deletes your media",
    detail:
      "Discovery, reconciliation, and trial expiry do not delete user-owned media or application data.",
    status: "verified",
    disclosure: "capability",
    evidenceIds: [
      "evidence-website-routes-pricing-claims",
      "evidence-native-current-readme",
      "evidence-native-current-architecture",
    ],
    nativeVersion: "native source 2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: [
      "home",
      "product",
      "workflow",
      "pricing",
      "security",
      "support",
      "support-licensing",
    ],
  },
  {
    id: "claim-unqualified-paths-fail-closed",
    short: "Unqualified paths fail closed",
    detail:
      "Unqualified image families, automation outside the named routes, custom scripts, and unsupported Secure Boot paths stay blocked.",
    status: "verified",
    disclosure: "capability",
    evidenceIds: [
      "evidence-website-product-contract",
      "evidence-native-current-architecture",
      "evidence-native-current-known-limitations",
    ],
    nativeVersion: "native source 2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: ["home", "product", "workflow", "security", "support"],
  },
  {
    id: "claim-boot-profile-control",
    short: "Boot profiles keep each boot plan explicit",
    detail:
      "A boot profile keeps the selected source, firmware path, managed material, delivery policy, and attended or unattended setup choices together. A profile is configuration, not proof that an unqualified client will install successfully.",
    status: "verified",
    disclosure: "capability",
    evidenceIds: ["evidence-native-boot-profile-model"],
    nativeVersion: "native source 2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: ["home", "product", "workflow"],
  },
  {
    id: "claim-recipe-pack-trust-boundary",
    short: "Recipe packs are signed and declarative",
    detail:
      "IPXEase verifies canonical recipe content, signer trust, and immutable versions before activation, with rollback to a previously trusted version. A valid pack does not qualify a client route.",
    status: "verified",
    disclosure: "capability",
    evidenceIds: ["evidence-native-recipe-pack-trust", "evidence-native-recipe-pack-model"],
    nativeVersion: "native source 2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: ["home", "product", "workflow", "security"],
  },
  {
    id: "claim-ubuntu-q1-qualified",
    short: "Ubuntu 24.04.4 QEMU UEFI route qualified",
    detail:
      "Retained qualification covers Ubuntu 24.04.4 Desktop amd64 through the reviewed QEMU UEFI attended and unattended routes.",
    status: "verified",
    disclosure: "capability",
    evidenceIds: [
      "evidence-native-q1-q2-completion",
      "evidence-native-supported-image-matrix",
      "evidence-native-current-known-limitations",
    ],
    nativeVersion: "R0 Q1 retained Ubuntu qualification at native source 2770a7b",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: [
      "home",
      "product",
      "workflow",
      "pricing",
      "business",
      "download",
      "release-notes",
      "release-note",
      "support",
    ],
  },
  {
    id: "claim-windows-protected-smb-qualified",
    short: "Protected SMB delivery qualified for the exact Windows route",
    detail:
      "For the admitted Windows session, setup media uses authenticated SMB 2/3 with read-only access, no guest access, a one-time credential, per-session access control, signing, and encryption. Retained qualification is limited to the reviewed host-only QEMU topology.",
    status: "verified",
    disclosure: "capability",
    evidenceIds: ["evidence-native-q1-q2-completion", "evidence-native-windows-smb-admission"],
    nativeVersion: "R0 Q2 retained Windows qualification at native source 2770a7b",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: [
      "home",
      "product",
      "workflow",
      "download",
      "release-notes",
      "release-note",
      "security",
      "support",
    ],
  },
  {
    id: "claim-windows-setup-overrides",
    short: "Optional Windows Setup eligibility-check overrides",
    detail:
      "Optional Windows Setup overrides can bypass checks for TPM, Secure Boot, RAM, storage, and CPU. Enabling an override weakens a setup guardrail; it does not prove installation success, hardware compatibility, or support. These settings bypass Windows Setup eligibility checks; they do not enable firmware Secure Boot or make Secure Boot supported.",
    status: "verified",
    disclosure: "capability",
    evidenceIds: [
      "evidence-native-windows-unattended-model",
      "evidence-native-windows-unattended-serializer",
    ],
    nativeVersion: "native source 2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: ["product", "workflow", "security", "support"],
  },
  {
    id: "claim-windows-local-administrator-account",
    short: "A separate local administrator can be configured",
    detail:
      "Unattended setup can create a named local account in the Administrators group. Those credentials are separate from the temporary SMB delivery credential.",
    status: "verified",
    disclosure: "capability",
    evidenceIds: [
      "evidence-native-windows-unattended-model",
      "evidence-native-windows-unattended-serializer",
    ],
    nativeVersion: "native source 2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: ["product", "workflow", "security", "support"],
  },
  {
    id: "claim-windows-driver-source-inventory",
    short: "Windows driver sources can be inventoried",
    detail:
      "IPXEase can catalogue Windows driver sources and bind that inventory to a boot profile. Automatic extraction, injection, and publication are not a qualified driver-delivery claim.",
    status: "verified",
    disclosure: "capability",
    evidenceIds: ["evidence-native-driver-catalog-model"],
    nativeVersion: "native source 2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: ["home", "product", "workflow", "support"],
  },
  {
    id: "claim-release-prelaunch",
    short: "IPXEase is in prelaunch",
    detail:
      "The website remains in prelaunch until a verified release manifest unlocks a later state.",
    status: "verified",
    disclosure: "commercial-decision",
    evidenceIds: [
      "evidence-website-product-contract",
      "evidence-native-build97-private-package",
      "evidence-native-current-known-limitations",
    ],
    nativeVersion: "0.1.0 Build 97 private app/helper package",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: [
      "home",
      "product",
      "workflow",
      "pricing",
      "business",
      "download",
      "release-notes",
      "security",
      "support",
      "support-contact",
    ],
  },
  {
    id: "claim-paused-release-unavailable",
    short: "Paused releases are unavailable for new downloads",
    detail:
      "A paused release remains unavailable for new downloads until its release review and publication gates pass again.",
    status: "verified",
    disclosure: "commercial-decision",
    evidenceIds: ["evidence-website-routes-pricing-claims", "evidence-website-commerce-contract"],
    nativeVersion: null,
    ...CONTENT_REVIEW,
    allowedRoutes: [
      "download",
      "release-notes",
      "release-note",
      "security",
      "support",
      "account-downloads",
    ],
  },
  {
    id: "claim-recalled-release-unavailable",
    short: "Recalled releases are unavailable for new downloads",
    detail:
      "A recalled release remains unavailable for new downloads, and new customer download links are invalidated.",
    status: "verified",
    disclosure: "commercial-decision",
    evidenceIds: ["evidence-website-routes-pricing-claims", "evidence-website-commerce-contract"],
    nativeVersion: null,
    ...CONTENT_REVIEW,
    allowedRoutes: [
      "download",
      "release-notes",
      "release-note",
      "security",
      "support",
      "account-downloads",
    ],
  },
  {
    id: "claim-trial-launch-terms",
    short: "14-day no-card launch trial",
    detail:
      "The owner-approved launch plan is a free 14-day trial with no payment card, starting at first successful activation.",
    status: "verified",
    disclosure: "commercial-decision",
    evidenceIds: ["evidence-website-routes-pricing-claims", "evidence-website-commerce-contract"],
    nativeVersion: null,
    ...CONTENT_REVIEW,
    allowedRoutes: ["home", "pricing", "business", "support-licensing"],
  },
  {
    id: "claim-personal-launch-terms",
    short: "£99 Personal launch plan",
    detail:
      "The owner-approved Personal launch plan is £99 once, for one person and two active Macs, with current-major rights and 12 months of updates.",
    status: "verified",
    disclosure: "commercial-decision",
    evidenceIds: ["evidence-website-routes-pricing-claims", "evidence-website-commerce-contract"],
    nativeVersion: null,
    ...CONTENT_REVIEW,
    allowedRoutes: ["home", "pricing", "support-licensing"],
  },
  {
    id: "claim-pro-launch-terms",
    short: "£15 monthly or £150 annual Pro launch plan",
    detail:
      "The owner-approved Pro launch plan is £15 monthly or £150 annually for one commercial operator and five active Macs.",
    status: "verified",
    disclosure: "commercial-decision",
    evidenceIds: ["evidence-website-routes-pricing-claims", "evidence-website-commerce-contract"],
    nativeVersion: null,
    ...CONTENT_REVIEW,
    allowedRoutes: ["home", "pricing", "business", "support-licensing"],
  },
  {
    id: "claim-business-launch-terms",
    short: "Business launch plan from £749 annually",
    detail:
      "The owner-approved Business launch plan starts at £749 annually for five members and ten active Macs.",
    status: "verified",
    disclosure: "commercial-decision",
    evidenceIds: ["evidence-website-routes-pricing-claims", "evidence-website-commerce-contract"],
    nativeVersion: null,
    ...CONTENT_REVIEW,
    allowedRoutes: ["home", "pricing", "business"],
  },
  {
    id: "claim-release-brand-identity",
    short: "No public artifact is approved under the IPXEase identity",
    detail:
      "The private Build 97 package does not bind the IPXEase name to a signed and notarised public artifact identity.",
    status: "unavailable",
    disclosure: "limitation",
    evidenceIds: [
      "evidence-owner-brand-name",
      "evidence-native-build97-private-package",
      "evidence-native-current-known-limitations",
    ],
    nativeVersion: "0.1.0 Build 97 private app/helper package",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: [
      "home",
      "product",
      "workflow",
      "download",
      "release-notes",
      "release-note",
      "security",
      "support",
    ],
  },
  {
    id: "claim-public-download-available",
    short: "No public download is available",
    detail:
      "The private Build 97 package is not a public artifact. No release has passed the immutable manifest, signing, notarisation, and clean-install gates required for download availability.",
    status: "unavailable",
    disclosure: "limitation",
    evidenceIds: [
      "evidence-native-build97-private-package",
      "evidence-native-current-known-limitations",
    ],
    nativeVersion: "0.1.0 Build 97 private app/helper package",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: [
      "home",
      "product",
      "workflow",
      "pricing",
      "download",
      "release-notes",
      "release-note",
      "support",
    ],
  },
  {
    id: "claim-signed-notarised-public-release",
    short: "No signed and notarised public release is approved",
    detail:
      "The private R0 package is ad-hoc signed. It does not prove a signed, notarised, Gatekeeper-ready public release.",
    status: "unavailable",
    disclosure: "limitation",
    evidenceIds: [
      "evidence-native-build97-private-package",
      "evidence-native-current-known-limitations",
    ],
    nativeVersion: "0.1.0 Build 97 private app/helper package",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: [
      "home",
      "product",
      "workflow",
      "download",
      "release-notes",
      "release-note",
      "security",
      "support",
    ],
  },
  {
    id: "claim-broad-client-compatibility",
    short: "Broad client compatibility is not qualified",
    detail:
      "Only the named Ubuntu and Windows QEMU UEFI routes are qualified. That evidence does not qualify every operating system, firmware, physical client, or network path.",
    status: "unavailable",
    disclosure: "limitation",
    evidenceIds: [
      "evidence-native-q1-q2-completion",
      "evidence-native-supported-image-matrix",
      "evidence-native-current-known-limitations",
    ],
    nativeVersion: "native source 2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: [
      "home",
      "product",
      "workflow",
      "pricing",
      "business",
      "download",
      "release-notes",
      "release-note",
      "support",
    ],
  },
  {
    id: "claim-multi-client-qualified",
    short: "Multi-client and fleet behaviour is not qualified",
    detail:
      "Retained qualification does not cover simultaneous clients, fleet scale, or one profile across multiple admitted clients. Protected Windows SMB sessions are client-bound and reject cross-client reuse.",
    status: "unavailable",
    disclosure: "limitation",
    evidenceIds: [
      "evidence-native-windows-session-binding",
      "evidence-native-concurrent-client-open",
      "evidence-native-current-known-limitations",
    ],
    nativeVersion: "native source 2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: ["home", "product", "workflow"],
  },
  {
    id: "claim-windows-q2-qualified",
    short: "Windows 11 IoT LTSC protected-SMB QEMU UEFI route qualified",
    detail:
      "Retained qualification covers Windows 11 IoT Enterprise LTSC 2024 x64, build 26100.1742, image index 2, through the reviewed protected-SMB QEMU UEFI attended and unattended routes.",
    status: "verified",
    disclosure: "capability",
    evidenceIds: [
      "evidence-native-q1-q2-completion",
      "evidence-native-supported-image-matrix",
      "evidence-native-current-known-limitations",
    ],
    nativeVersion: "R0 Q2 retained Windows qualification at native source 2770a7b",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: [
      "home",
      "product",
      "workflow",
      "pricing",
      "business",
      "download",
      "release-notes",
      "release-note",
      "support",
    ],
  },
  {
    id: "claim-secure-boot-qualified",
    short: "Secure Boot — Staged / Action Required",
    detail:
      "Trust-path staging and negative controls exist, but the required positive Ubuntu route did not reach the graphical entrypoint. Secure Boot remains unsupported for production.",
    status: "unavailable",
    disclosure: "limitation",
    evidenceIds: [
      "evidence-native-secure-boot-matrix",
      "evidence-native-supported-image-matrix",
      "evidence-native-current-known-limitations",
    ],
    nativeVersion: "native source 2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: ["product", "workflow", "download", "release-notes", "security", "support"],
  },
  {
    id: "claim-automated-install-qualified",
    short: "Broad automated installation is not qualified",
    detail:
      "Attended and unattended outcomes are retained only for the named Ubuntu and Windows QEMU UEFI routes. No broader automated-installation claim is qualified.",
    status: "unavailable",
    disclosure: "limitation",
    evidenceIds: [
      "evidence-native-q1-q2-completion",
      "evidence-native-supported-image-matrix",
      "evidence-native-current-known-limitations",
    ],
    nativeVersion: "native source 2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: ["product", "workflow", "download", "release-notes", "support"],
  },
  {
    id: "claim-broader-linux-qualified",
    short: "Broader Linux qualification remains open",
    detail:
      "Only the named Ubuntu 24.04.4 Desktop amd64 QEMU UEFI route is qualified. Debian, Fedora, Arch, and derivative families are detection-only.",
    status: "unavailable",
    disclosure: "limitation",
    evidenceIds: [
      "evidence-native-supported-image-matrix",
      "evidence-native-current-known-limitations",
    ],
    nativeVersion: "native source 2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: ["home", "product", "workflow", "download", "release-notes", "support"],
  },
  {
    id: "claim-legacy-bios-qualified",
    short: "Legacy BIOS qualification remains open",
    detail:
      "The current retained Ubuntu and Windows qualifications are UEFI routes. Legacy BIOS remains unqualified.",
    status: "unavailable",
    disclosure: "limitation",
    evidenceIds: [
      "evidence-native-supported-image-matrix",
      "evidence-native-current-known-limitations",
    ],
    nativeVersion: "native source 2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: ["product", "workflow", "download", "release-notes", "support"],
  },
  {
    id: "claim-windows-driver-delivery-qualified",
    short: "Automatic Windows driver delivery is not qualified",
    detail:
      "Driver-source inventory exists, but automatic extraction, injection, and publication remain unqualified.",
    status: "unavailable",
    disclosure: "limitation",
    evidenceIds: ["evidence-native-driver-catalog-model"],
    nativeVersion: "native source 2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: ["product", "workflow", "download", "release-notes", "support"],
  },
  {
    id: "claim-physical-client-qualified",
    short: "Physical-client qualification remains open",
    detail:
      "Current retained client qualification is virtual QEMU evidence. Physical-client acceptance remains open.",
    status: "unavailable",
    disclosure: "limitation",
    evidenceIds: [
      "evidence-native-q1-q2-completion",
      "evidence-native-current-known-limitations",
      "evidence-native-secure-boot-matrix",
    ],
    nativeVersion: "native source 2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: ["home", "product", "workflow", "download", "release-notes", "support"],
  },
  {
    id: "claim-macos-pxe-client-qualified",
    short: "macOS is not a claimed PXE client",
    detail:
      "IPXEase does not claim macOS as a PXE client, and no reviewed current contract supports Mac-to-Mac network boot.",
    status: "unavailable",
    disclosure: "limitation",
    evidenceIds: ["evidence-native-current-readme", "evidence-native-current-architecture"],
    nativeVersion: "native source 2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: ["product", "workflow", "download", "release-notes", "support"],
  },
  {
    id: "claim-source-in-place-publication",
    short: "Source-in-place publication is planned",
    detail:
      "Referenced media can avoid the initial copy, but the trusted publication path still requires managed preparation.",
    status: "planned",
    disclosure: "roadmap",
    evidenceIds: ["evidence-native-consolidated-status", "evidence-native-architecture"],
    nativeVersion: null,
    ...CONTENT_REVIEW,
    allowedRoutes: ["product", "workflow"],
  },
  {
    id: "claim-live-checkout-available",
    short: "Live checkout is not enabled",
    detail:
      "Checkout remains blocked until catalogue, tax, legal, licensing, and end-to-end sandbox gates pass.",
    status: "unavailable",
    disclosure: "limitation",
    evidenceIds: ["evidence-website-product-contract", "evidence-website-commerce-contract"],
    nativeVersion: null,
    ...CONTENT_REVIEW,
    allowedRoutes: ["pricing", "business", "support"],
  },
  {
    id: "claim-business-organisation-controls",
    short: "Business organisation controls are planned",
    detail:
      "Organisation ownership, transferable activations, and procurement workflows remain planned until the account and commerce gates pass.",
    status: "planned",
    disclosure: "roadmap",
    evidenceIds: ["evidence-website-routes-pricing-claims", "evidence-website-commerce-contract"],
    nativeVersion: null,
    ...CONTENT_REVIEW,
    allowedRoutes: ["pricing", "business", "support-licensing"],
  },
  {
    id: "claim-business-offline-licence",
    short: "Business offline licensing is planned",
    detail:
      "The offline licence-file option remains a launch-plan right pending policy, implementation, security, and legal approval.",
    status: "planned",
    disclosure: "roadmap",
    evidenceIds: ["evidence-website-routes-pricing-claims", "evidence-website-commerce-contract"],
    nativeVersion: null,
    ...CONTENT_REVIEW,
    allowedRoutes: ["pricing", "business", "support-licensing"],
  },
  {
    id: "claim-support-service-level",
    short: "No support response time is approved",
    detail:
      "Support channels are part of the launch recommendation, but no response-time service level is approved.",
    status: "unavailable",
    disclosure: "limitation",
    evidenceIds: ["evidence-website-routes-pricing-claims", "evidence-website-commerce-contract"],
    nativeVersion: null,
    ...CONTENT_REVIEW,
    allowedRoutes: ["pricing", "business", "security", "support", "support-contact"],
  },
  {
    id: "claim-exact-macos-release-support",
    short: "Exact macOS release support is not published",
    detail:
      "The private package contains arm64 and x86_64 binaries, but binary architecture does not establish Intel-host acceptance. A public release manifest must name and prove its supported macOS range and architectures.",
    status: "unavailable",
    disclosure: "limitation",
    evidenceIds: [
      "evidence-native-build97-private-package",
      "evidence-native-current-known-limitations",
    ],
    nativeVersion: "0.1.0 Build 97 private app/helper package",
    ...CURRENT_NATIVE_REVIEW,
    allowedRoutes: ["home", "product", "download", "release-notes", "release-note", "support"],
  },
]);

const evidenceById = new Map(evidenceRecords.map((record) => [record.id, record]));
const claimById = new Map(claimRecords.map((claim) => [claim.id, claim]));
// `claimRecords` is the canonical claim collection.
// Consumers derive any ID-only projection at their own boundary.

export type PublicProductClaim = ProductClaim & {
  evidencePaths: string[];
};

export type ClaimPublicationErrorCode =
  | "claim-not-found"
  | "route-not-allowed"
  | "claim-not-verified"
  | "claim-expired"
  | "evidence-missing"
  | "evidence-expired"
  | "invalid-disclosure";

export class ClaimPublicationError extends Error {
  readonly code: ClaimPublicationErrorCode;
  readonly claimId: string;

  constructor(code: ClaimPublicationErrorCode, claimId: string, message: string) {
    super(message);
    this.name = "ClaimPublicationError";
    this.code = code;
    this.claimId = claimId;
  }
}

function evidencePath(record: EvidenceRecord): string {
  return record.location.kind === "repository" ? record.location.path : record.location.url;
}

function assertClaimEvidenceCurrent(
  claim: ProductClaim,
  at: Date,
  recordsById: ReadonlyMap<string, EvidenceRecord> = evidenceById,
): EvidenceRecord[] {
  if (isExpired(claim.expiresAt, at)) {
    throw new ClaimPublicationError(
      "claim-expired",
      claim.id,
      `Claim ${claim.id} expired at ${claim.expiresAt}`,
    );
  }

  return claim.evidenceIds.map((evidenceId) => {
    const evidence = recordsById.get(evidenceId);
    if (!evidence) {
      throw new ClaimPublicationError(
        "evidence-missing",
        claim.id,
        `Claim ${claim.id} references missing evidence ${evidenceId}`,
      );
    }
    if (isExpired(evidence.expiresAt, at)) {
      throw new ClaimPublicationError(
        "evidence-expired",
        claim.id,
        `Evidence ${evidenceId} expired at ${evidence.expiresAt}`,
      );
    }
    return evidence;
  });
}

function requireClaim(
  claimId: string,
  recordsById: ReadonlyMap<string, ProductClaim> = claimById,
): ProductClaim {
  const claim = recordsById.get(claimId);
  if (!claim) {
    throw new ClaimPublicationError("claim-not-found", claimId, `Unknown product claim ${claimId}`);
  }
  return claim;
}

function assertAllowedRoute(claim: ProductClaim, routeId: RouteId): void {
  if (!claim.allowedRoutes.includes(routeId)) {
    throw new ClaimPublicationError(
      "route-not-allowed",
      claim.id,
      `Claim ${claim.id} is not allowed on route ${routeId}`,
    );
  }
}

export function selectVerifiedClaim(
  claimId: string,
  routeId: RouteId,
  at: Date = new Date(),
): PublicProductClaim {
  const claim = requireClaim(claimId);
  assertAllowedRoute(claim, routeId);
  if (claim.status !== "verified") {
    throw new ClaimPublicationError(
      "claim-not-verified",
      claim.id,
      `Claim ${claim.id} has status ${claim.status}`,
    );
  }
  const evidence = assertClaimEvidenceCurrent(claim, at);
  return {
    ...claim,
    evidencePaths: evidence.map(evidencePath),
  };
}

export function selectVerifiedClaimFromLedger(
  ledger: {
    claims: readonly ProductClaim[];
    evidence: readonly EvidenceRecord[];
  },
  claimId: string,
  routeId: RouteId,
  at: Date = new Date(),
): PublicProductClaim {
  const localClaims = new Map(ledger.claims.map((claim) => [claim.id, claim]));
  const localEvidence = new Map(ledger.evidence.map((record) => [record.id, record]));
  const claim = requireClaim(claimId, localClaims);
  assertAllowedRoute(claim, routeId);
  if (claim.status !== "verified") {
    throw new ClaimPublicationError(
      "claim-not-verified",
      claim.id,
      `Claim ${claim.id} has status ${claim.status}`,
    );
  }
  const evidence = assertClaimEvidenceCurrent(claim, at, localEvidence);
  return {
    ...claim,
    evidencePaths: evidence.map(evidencePath),
  };
}

export function selectVerifiedClaimsForRoute(
  routeId: RouteId,
  at: Date = new Date(),
): PublicProductClaim[] {
  return claimRecords
    .filter((claim) => claim.status === "verified" && claim.allowedRoutes.includes(routeId))
    .map((claim) => selectVerifiedClaim(claim.id, routeId, at));
}

export function getVerifiedClaimsForRoute(
  routePath: string,
  at: Date = new Date(),
): PublicProductClaim[] {
  return selectVerifiedClaimsForRoute(getRouteByPath(routePath).id, at);
}

export function selectClaimDisclosure(
  claimId: string,
  routeId: RouteId,
  at: Date = new Date(),
): PublicProductClaim {
  const claim = requireClaim(claimId);
  assertAllowedRoute(claim, routeId);
  if (claim.status === "verified" || !["limitation", "roadmap"].includes(claim.disclosure)) {
    throw new ClaimPublicationError(
      "invalid-disclosure",
      claim.id,
      `Claim ${claim.id} is not a planned or unavailable disclosure`,
    );
  }
  const evidence = assertClaimEvidenceCurrent(claim, at);
  return {
    ...claim,
    evidencePaths: evidence.map(evidencePath),
  };
}

export function selectClaimDisclosuresForRoute(
  routeId: RouteId,
  at: Date = new Date(),
): PublicProductClaim[] {
  return claimRecords
    .filter(
      (claim) =>
        claim.status !== "verified" &&
        ["limitation", "roadmap"].includes(claim.disclosure) &&
        claim.allowedRoutes.includes(routeId),
    )
    .map((claim) => selectClaimDisclosure(claim.id, routeId, at));
}

export function assertClaimReferencesExist(referencedClaimIds: readonly string[]): void {
  for (const claimId of referencedClaimIds) {
    requireClaim(claimId);
  }
}

export function assertClaimsAllowedForRoute(
  referencedClaimIds: readonly string[],
  routeId: RouteId,
): void {
  for (const claimId of referencedClaimIds) {
    assertAllowedRoute(requireClaim(claimId), routeId);
  }
}

for (const claim of claimRecords) {
  for (const evidenceId of claim.evidenceIds) {
    if (!evidenceById.has(evidenceId)) {
      throw new Error(`Claim ${claim.id} references missing evidence ${evidenceId}`);
    }
  }
}
