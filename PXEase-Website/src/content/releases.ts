import { z } from "zod";

// cspell:ignore diskimage

import {
  assertClaimReferencesExist,
  assertClaimsAllowedForRoute,
  evidenceRecords,
  selectVerifiedClaim,
  type EvidenceRecord,
  type PublicProductClaim,
} from "./claims";
import { routeIdSchema } from "./route-ids";
import {
  claimIdSchema,
  evidenceIdSchema,
  isoDateSchema,
  isoDateTimeSchema,
  isExpired,
  nonEmptyStringSchema,
  repositoryPathSchema,
} from "./schema";

export const releaseStateSchema = z.enum([
  "prelaunch",
  "private_beta",
  "public_trial",
  "available",
  "paused",
  "recalled",
]);
export type ReleaseState = z.infer<typeof releaseStateSchema>;

export const releaseCtaSchema = z.strictObject({
  state: releaseStateSchema,
  label: nonEmptyStringSchema,
  description: nonEmptyStringSchema,
  action: z.enum([
    "trial-list",
    "request-access",
    "start-trial",
    "download",
    "release-updates",
    "security-notice",
  ]),
  routeId: routeIdSchema,
  requiresAccount: z.boolean(),
  requiresApprovedRelease: z.boolean(),
});

export type ReleaseCta = z.infer<typeof releaseCtaSchema>;

export const releaseLimitationIdSchema = z.enum([
  "release-public-artifact-unapproved",
  "release-macos-support-range-unapproved",
  "release-client-paths-evidence-bounded",
]);
export type ReleaseLimitationId = z.infer<typeof releaseLimitationIdSchema>;

export const releaseCtas = z.record(releaseStateSchema, releaseCtaSchema).parse({
  prelaunch: {
    state: "prelaunch",
    label: "Join the trial list",
    description:
      "IPXEase is not available to download yet. Ask to hear when a verified trial release is ready.",
    action: "trial-list",
    routeId: "home",
    requiresAccount: false,
    requiresApprovedRelease: false,
  },
  private_beta: {
    state: "private_beta",
    label: "Request access",
    description: "Private beta access is eligibility-based and does not imply a public download.",
    action: "request-access",
    routeId: "register",
    requiresAccount: true,
    requiresApprovedRelease: false,
  },
  public_trial: {
    state: "public_trial",
    label: "Start 14-day trial",
    description:
      "Create an account for the no-card trial. The 14 days start at first successful activation.",
    action: "start-trial",
    routeId: "register",
    requiresAccount: true,
    requiresApprovedRelease: true,
  },
  available: {
    state: "available",
    label: "Download IPXEase",
    description: "Review the approved release evidence, then request an account-aware download.",
    action: "download",
    routeId: "account-downloads",
    requiresAccount: true,
    requiresApprovedRelease: true,
  },
  paused: {
    state: "paused",
    label: "Get release updates",
    description:
      "The current release is paused. No stale binary is presented while the release is reviewed.",
    action: "release-updates",
    routeId: "download",
    requiresAccount: false,
    requiresApprovedRelease: false,
  },
  recalled: {
    state: "recalled",
    label: "Read the security notice",
    description:
      "The affected release is unavailable. Read the approved notice for remediation and safe next steps.",
    action: "security-notice",
    routeId: "security",
    requiresAccount: false,
    requiresApprovedRelease: false,
  },
});

const releaseGateSchema = z.strictObject({
  hash: z.literal("passed"),
  signing: z.literal("passed"),
  notarisation: z.literal("passed"),
  malwareScan: z.literal("passed"),
  cleanInstallAndLaunch: z.literal("passed"),
});

export const approvedReleaseArtifactContentTypeSchema = z.enum([
  "application/zip",
  "application/x-apple-diskimage",
  "application/vnd.apple.installer+xml",
]);

const bundleBuildVersionSchema = z
  .string()
  .regex(/^[0-9]+(?:\.[0-9]+){0,3}$/, "Expected a machine-readable bundle version");
const threePartMacosVersionSchema = z
  .string()
  .regex(/^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$/, "Expected a three-part macOS version");

function compareThreePartVersions(left: string, right: string): number {
  const leftParts = left.split(".").map(Number);
  const rightParts = right.split(".").map(Number);
  for (let index = 0; index < 3; index += 1) {
    const difference = (leftParts[index] ?? 0) - (rightParts[index] ?? 0);
    if (difference !== 0) return difference;
  }
  return 0;
}

export const approvedReleaseCompatibilitySchema = z.strictObject({
  macOS: z
    .strictObject({
      minimum: threePartMacosVersionSchema,
      maximum: threePartMacosVersionSchema.optional(),
    })
    .superRefine((compatibility, context) => {
      if (
        compatibility.maximum !== undefined &&
        compareThreePartVersions(compatibility.minimum, compatibility.maximum) > 0
      ) {
        context.addIssue({
          code: "custom",
          message: "Maximum macOS version cannot be lower than minimum",
          path: ["maximum"],
        });
      }
    }),
});

export const approvedReleaseManifestSchema = z.strictObject({
  version: nonEmptyStringSchema,
  buildVersion: bundleBuildVersionSchema,
  state: z.enum(["available", "paused", "recalled"]),
  publishedAt: isoDateSchema,
  compatibility: approvedReleaseCompatibilitySchema,
  architectures: z.array(z.enum(["arm64", "x86_64"])).min(1),
  artifactObjectVersionId: nonEmptyStringSchema,
  artifactSizeBytes: z.number().int().positive(),
  artifactSha256: z.string().regex(/^[a-f0-9]{64}$/),
  artifactContentType: approvedReleaseArtifactContentTypeSchema,
  appleTeamIdentity: nonEmptyStringSchema,
  notarisationEvidence: nonEmptyStringSchema,
  releaseNotesSlug: nonEmptyStringSchema,
  knownLimitationIds: z.array(releaseLimitationIdSchema).min(1),
  // This is the sole W05 eligibility.productKeys member, not a second entitlement key.
  minimumEntitlement: nonEmptyStringSchema,
  approvedBy: nonEmptyStringSchema,
  approvalDate: isoDateSchema,
  rollbackPredecessor: nonEmptyStringSchema.nullable(),
  gates: releaseGateSchema,
});

export type ApprovedReleaseManifest = z.infer<typeof approvedReleaseManifestSchema>;

// No public candidate has passed the release gates. This remains null until W18
// supplies an approved immutable manifest through its canonical producer path.
export const currentApprovedRelease: ApprovedReleaseManifest | null = null;

export const currentReleaseState = z
  .strictObject({
    state: z.literal("prelaunch"),
    effectiveDate: isoDateSchema,
    claimIds: z.array(claimIdSchema).min(1),
    approvedRelease: z.null(),
    mailingActionStatus: z.literal("pending-double-opt-in-integration"),
  })
  .parse({
    state: "prelaunch",
    effectiveDate: "2026-08-29",
    claimIds: ["claim-release-prelaunch", "claim-public-download-available"],
    approvedRelease: currentApprovedRelease,
    mailingActionStatus: "pending-double-opt-in-integration",
  });

export const prelaunchStripCopy = z
  .strictObject({
    text: nonEmptyStringSchema,
    detail: nonEmptyStringSchema,
    claimIds: z.array(claimIdSchema).min(1),
  })
  .parse({
    text: "Private R0 · Universal arm64 + x86_64 Mac binaries · Intel-host acceptance and an approved signed and notarised public download remain open.",
    detail:
      "The private R0 app and helper package contain arm64 and x86_64 slices. Binary architecture is not Intel-host acceptance, and the private ad-hoc package is not an approved public release.",
    claimIds: [
      "claim-release-prelaunch",
      "claim-private-universal-host-package",
      "claim-signed-notarised-public-release",
    ],
  });

export const releaseDownloadCopy = z
  .strictObject({
    eyebrow: nonEmptyStringSchema,
    headline: nonEmptyStringSchema,
    summary: nonEmptyStringSchema,
    statusLabel: nonEmptyStringSchema,
    requirementLabel: nonEmptyStringSchema,
    limitationHeading: nonEmptyStringSchema,
    limitationBody: nonEmptyStringSchema,
    primaryCta: releaseCtaSchema,
    secondaryRouteId: routeIdSchema,
    claimIds: z.array(claimIdSchema).min(1),
  })
  .parse({
    eyebrow: "Release status",
    headline: "IPXEase is not available to download yet",
    summary:
      "A private Build 97 app/helper package contains arm64 and x86_64 binaries. It is ad-hoc signed, does not establish Intel-host acceptance, and is not an approved signed and notarised public release.",
    statusLabel: "Prelaunch",
    requirementLabel:
      "A future release must bind the IPXEase name to its artifact identity and publish its supported macOS range, architectures, hash, signing and notarisation evidence.",
    limitationHeading: "What is still open",
    limitationBody:
      "Retained qualification is limited to the named Ubuntu and Windows QEMU UEFI routes. Physical clients, broader Linux, legacy BIOS, Secure Boot, Intel-host acceptance and public release remain open.",
    primaryCta: releaseCtas.prelaunch,
    secondaryRouteId: "release-notes",
    claimIds: [
      "claim-release-prelaunch",
      "claim-release-brand-identity",
      "claim-public-download-available",
      "claim-signed-notarised-public-release",
      "claim-private-universal-host-package",
      "claim-ubuntu-q1-qualified",
      "claim-windows-q2-qualified",
      "claim-broad-client-compatibility",
      "claim-broader-linux-qualified",
      "claim-legacy-bios-qualified",
      "claim-physical-client-qualified",
      "claim-secure-boot-qualified",
      "claim-automated-install-qualified",
      "claim-exact-macos-release-support",
    ],
  });

export const releaseNoteStatusSchema = z.enum(["draft", "approved", "withdrawn"]);

export const reviewedReleaseLimitationSchema = z.strictObject({
  id: releaseLimitationIdSchema,
  copy: nonEmptyStringSchema,
  claimId: claimIdSchema,
  evidenceIds: z.array(evidenceIdSchema).min(1),
  reviewStatus: z.literal("reviewed"),
  reviewedAt: isoDateTimeSchema,
  expiresAt: isoDateTimeSchema,
});

export type ReviewedReleaseLimitation = z.infer<typeof reviewedReleaseLimitationSchema>;

export const reviewedReleaseLimitations = z.array(reviewedReleaseLimitationSchema).parse([
  {
    id: "release-public-artifact-unapproved",
    copy: "The private Build 97 package is ad-hoc signed; no signed and notarised public artifact is approved.",
    claimId: "claim-signed-notarised-public-release",
    evidenceIds: [
      "evidence-native-build97-private-package",
      "evidence-native-current-known-limitations",
    ],
    reviewStatus: "reviewed",
    reviewedAt: "2026-08-30T12:00:00+01:00",
    expiresAt: "2026-09-30T23:59:59+01:00",
  },
  {
    id: "release-macos-support-range-unapproved",
    copy: "The private package contains arm64 and x86_64 binaries, but Intel-host acceptance and an exact public macOS support range remain open.",
    claimId: "claim-exact-macos-release-support",
    evidenceIds: [
      "evidence-native-build97-private-package",
      "evidence-native-current-known-limitations",
    ],
    reviewStatus: "reviewed",
    reviewedAt: "2026-08-30T12:00:00+01:00",
    expiresAt: "2026-09-30T23:59:59+01:00",
  },
  {
    id: "release-client-paths-evidence-bounded",
    copy: "Only the named Ubuntu and Windows QEMU UEFI routes are qualified; physical clients, broader Linux, legacy BIOS and Secure Boot remain open.",
    claimId: "claim-broad-client-compatibility",
    evidenceIds: [
      "evidence-native-q1-q2-completion",
      "evidence-native-supported-image-matrix",
      "evidence-native-current-known-limitations",
    ],
    reviewStatus: "reviewed",
    reviewedAt: "2026-08-30T12:00:00+01:00",
    expiresAt: "2026-09-30T23:59:59+01:00",
  },
]);

const reviewedReleaseLimitationById = new Map(
  reviewedReleaseLimitations.map((limitation) => [limitation.id, limitation]),
);

export function getReviewedReleaseLimitation(
  limitationId: string,
  at: Date = new Date(),
): ReviewedReleaseLimitation | null {
  const parsedId = releaseLimitationIdSchema.safeParse(limitationId);
  if (!parsedId.success) return null;
  const limitation = reviewedReleaseLimitationById.get(parsedId.data);
  if (!limitation || isExpired(limitation.expiresAt, at)) return null;
  return limitation;
}

export const releaseStateNoticeIdSchema = z.enum([
  "notice-release-paused-verification-review",
  "notice-release-recalled-security-review",
  "notice-release-paused-rollback-required",
  "notice-release-recalled-rollback-required",
]);
export type ReleaseStateNoticeId = z.infer<typeof releaseStateNoticeIdSchema>;

export const releaseStateNoticeReasonCodeSchema = z.enum([
  "verification_review",
  "security_review",
  "rollback_required",
]);
export type ReleaseStateNoticeReasonCode = z.infer<typeof releaseStateNoticeReasonCodeSchema>;

const RELEASE_STATE_NOTICE_IDENTITY = {
  "notice-release-paused-verification-review": {
    state: "paused",
    reasonCode: "verification_review",
  },
  "notice-release-recalled-security-review": {
    state: "recalled",
    reasonCode: "security_review",
  },
  "notice-release-paused-rollback-required": {
    state: "paused",
    reasonCode: "rollback_required",
  },
  "notice-release-recalled-rollback-required": {
    state: "recalled",
    reasonCode: "rollback_required",
  },
} as const satisfies Readonly<
  Record<
    ReleaseStateNoticeId,
    Readonly<{
      state: "paused" | "recalled";
      reasonCode: ReleaseStateNoticeReasonCode;
    }>
  >
>;

const releaseStateNoticeCopySchema = z.strictObject({
  eyebrow: nonEmptyStringSchema,
  heading: nonEmptyStringSchema,
  summary: nonEmptyStringSchema,
  detail: nonEmptyStringSchema,
  nextAction: nonEmptyStringSchema,
});

export const reviewedReleaseStateNoticeSchema = z
  .strictObject({
    noticeId: releaseStateNoticeIdSchema,
    state: z.enum(["paused", "recalled"]),
    reasonCode: releaseStateNoticeReasonCodeSchema,
    copy: releaseStateNoticeCopySchema,
    seo: z.strictObject({
      title: nonEmptyStringSchema,
      description: nonEmptyStringSchema,
      index: z.literal(false),
    }),
    claimIds: z.array(claimIdSchema).min(1),
    evidenceIds: z.array(evidenceIdSchema).min(1),
    reviewStatus: z.literal("reviewed"),
    reviewer: z.strictObject({
      name: nonEmptyStringSchema,
      role: nonEmptyStringSchema,
    }),
    reviewedAt: isoDateTimeSchema,
    expiresAt: isoDateTimeSchema,
  })
  .superRefine((notice, context) => {
    const identity = RELEASE_STATE_NOTICE_IDENTITY[notice.noticeId];
    if (notice.state !== identity.state || notice.reasonCode !== identity.reasonCode) {
      context.addIssue({
        code: "custom",
        message: "Release-state notice ID, state and reason must match",
      });
    }
    if (Date.parse(notice.reviewedAt) >= Date.parse(notice.expiresAt)) {
      context.addIssue({
        code: "custom",
        message: "Release-state notice review must precede its expiry",
        path: ["expiresAt"],
      });
    }
    if (new Set(notice.claimIds).size !== notice.claimIds.length) {
      context.addIssue({
        code: "custom",
        message: "Release-state notice claim IDs must be unique",
        path: ["claimIds"],
      });
    }
    if (new Set(notice.evidenceIds).size !== notice.evidenceIds.length) {
      context.addIssue({
        code: "custom",
        message: "Release-state notice evidence IDs must be unique",
        path: ["evidenceIds"],
      });
    }
  });

export type ReviewedReleaseStateNotice = z.infer<typeof reviewedReleaseStateNoticeSchema>;

const RELEASE_NOTICE_REVIEW = {
  reviewStatus: "reviewed",
  reviewer: {
    name: "Terry",
    role: "IPXEase product owner",
  },
  reviewedAt: "2026-08-29T12:00:00+01:00",
  expiresAt: "2026-09-29T23:59:59+01:00",
} as const;

const RELEASE_NOTICE_EVIDENCE = [
  "evidence-website-routes-pricing-claims",
  "evidence-website-commerce-contract",
] as const;

export const reviewedReleaseStateNotices = z.array(reviewedReleaseStateNoticeSchema).parse([
  {
    noticeId: "notice-release-paused-verification-review",
    state: "paused",
    reasonCode: "verification_review",
    copy: {
      eyebrow: "Release paused",
      heading: "This IPXEase release is temporarily paused",
      summary: "New downloads are unavailable while its release evidence is reviewed.",
      detail:
        "A pause does not by itself establish a defect or security incident. This release will not be presented as available until its review and publication gates pass again.",
      nextAction:
        "Check the release page again later. Use another release only when your account presents it as approved and compatible.",
    },
    seo: {
      title: "IPXEase release temporarily paused",
      description: "This IPXEase release is unavailable while its evidence is reviewed.",
      index: false,
    },
    claimIds: ["claim-paused-release-unavailable"],
    evidenceIds: RELEASE_NOTICE_EVIDENCE,
    ...RELEASE_NOTICE_REVIEW,
  },
  {
    noticeId: "notice-release-recalled-security-review",
    state: "recalled",
    reasonCode: "security_review",
    copy: {
      eyebrow: "Release recalled",
      heading: "This IPXEase release has been recalled",
      summary:
        "New downloads are blocked while a potential security or integrity issue is reviewed.",
      detail:
        "The review has not yet established cause, affected systems or remediation. Follow only release-specific guidance that has been separately approved, and do not rely on a cached download link.",
      nextAction:
        "Check the Security and release pages for approved guidance. Contact support if you cannot determine a safe next step.",
    },
    seo: {
      title: "IPXEase release recalled",
      description:
        "This IPXEase release is unavailable while a security or integrity review continues.",
      index: false,
    },
    claimIds: ["claim-recalled-release-unavailable"],
    evidenceIds: RELEASE_NOTICE_EVIDENCE,
    ...RELEASE_NOTICE_REVIEW,
  },
  {
    noticeId: "notice-release-paused-rollback-required",
    state: "paused",
    reasonCode: "rollback_required",
    copy: {
      eyebrow: "Release paused for rollback",
      heading: "This IPXEase release is paused during rollback",
      summary:
        "New downloads are unavailable while an earlier approved release is considered for restoration.",
      detail:
        "An earlier release is restored only if its retained evidence, compatibility and reviewed content still pass. A recalled release is never revived.",
      nextAction:
        "Use only the release currently presented by your account as approved and compatible.",
    },
    seo: {
      title: "IPXEase release paused during rollback",
      description: "This IPXEase release is unavailable during a controlled rollback.",
      index: false,
    },
    claimIds: ["claim-paused-release-unavailable"],
    evidenceIds: RELEASE_NOTICE_EVIDENCE,
    ...RELEASE_NOTICE_REVIEW,
  },
  {
    noticeId: "notice-release-recalled-rollback-required",
    state: "recalled",
    reasonCode: "rollback_required",
    copy: {
      eyebrow: "Release recalled for rollback",
      heading: "This IPXEase release was recalled during rollback",
      summary:
        "New downloads for this release are blocked while an earlier approved release is restored.",
      detail:
        "The earlier release is restored only if its retained evidence, compatibility and reviewed content still pass. This recalled release cannot return to available state.",
      nextAction:
        "Use only the release currently presented by your account as approved and compatible.",
    },
    seo: {
      title: "IPXEase release recalled during rollback",
      description: "This IPXEase release is unavailable after a controlled rollback recall.",
      index: false,
    },
    claimIds: ["claim-recalled-release-unavailable"],
    evidenceIds: RELEASE_NOTICE_EVIDENCE,
    ...RELEASE_NOTICE_REVIEW,
  },
]);

const reviewedReleaseStateNoticeById = new Map(
  reviewedReleaseStateNotices.map((notice) => [notice.noticeId, notice]),
);

export function getReviewedReleaseStateNotice(
  noticeId: string,
  at: Date = new Date(),
): ReviewedReleaseStateNotice | null {
  const parsedId = releaseStateNoticeIdSchema.safeParse(noticeId);
  if (!parsedId.success || !Number.isFinite(at.getTime())) return null;
  const notice = reviewedReleaseStateNoticeById.get(parsedId.data);
  if (!notice || Date.parse(notice.reviewedAt) > at.getTime() || isExpired(notice.expiresAt, at)) {
    return null;
  }
  return notice;
}

export const releaseStateNoticeReferenceSchema = z.strictObject({
  noticeId: z.string().regex(/^[A-Za-z0-9][A-Za-z0-9._:-]{0,127}$/),
  releaseId: z.string().regex(/^[A-Za-z0-9][A-Za-z0-9._:-]{0,127}$/),
  state: z.enum(["paused", "recalled"]),
  reasonCode: z.string().regex(/^[a-z][a-z0-9_.-]{0,95}$/),
  effectiveAt: isoDateTimeSchema,
});

export type ReleaseStateNoticeReference = Readonly<{
  noticeId: string;
  releaseId: string;
  state: "paused" | "recalled";
  reasonCode: string;
  effectiveAt: string;
}>;

export const releaseNoteEntrySchema = z
  .strictObject({
    slug: z.string().regex(/^[a-z0-9]+(?:[.-][a-z0-9]+)*$/),
    version: nonEmptyStringSchema,
    title: nonEmptyStringSchema,
    summary: nonEmptyStringSchema,
    status: releaseNoteStatusSchema,
    releaseDate: isoDateSchema.nullable(),
    sourcePath: repositoryPathSchema,
    claimIds: z.array(claimIdSchema).min(1),
    evidenceIds: z.array(evidenceIdSchema).min(1),
    knownLimitationIds: z.array(releaseLimitationIdSchema).min(1),
    knownLimitations: z.array(nonEmptyStringSchema).min(1),
    seo: z.strictObject({
      title: nonEmptyStringSchema,
      description: nonEmptyStringSchema,
      index: z.boolean(),
    }),
  })
  .superRefine((entry, context) => {
    if (entry.status === "approved" && (!entry.releaseDate || !entry.seo.index)) {
      context.addIssue({
        code: "custom",
        message: "Approved release notes need a release date and indexable SEO record",
      });
    }
    if (entry.status !== "approved" && entry.seo.index) {
      context.addIssue({
        code: "custom",
        message: "Unapproved release notes must remain noindex",
        path: ["seo", "index"],
      });
    }
    if (new Set(entry.knownLimitationIds).size !== entry.knownLimitationIds.length) {
      context.addIssue({
        code: "custom",
        message: "Release-note limitation IDs must be unique",
        path: ["knownLimitationIds"],
      });
    }
    if (entry.knownLimitationIds.length !== entry.knownLimitations.length) {
      context.addIssue({
        code: "custom",
        message: "Release-note limitation IDs and copy must have matching lengths",
        path: ["knownLimitations"],
      });
    }
    entry.knownLimitationIds.forEach((limitationId, index) => {
      const limitation = reviewedReleaseLimitationById.get(limitationId);
      if (limitation && entry.knownLimitations[index] !== limitation.copy) {
        context.addIssue({
          code: "custom",
          message: `Release-note limitation ${limitationId} must use reviewed copy`,
          path: ["knownLimitations", index],
        });
      }
    });
  });

export type ReleaseNoteEntry = z.infer<typeof releaseNoteEntrySchema>;

export const releaseNoteEntries = z.array(releaseNoteEntrySchema).parse([
  {
    slug: "0.1.0-development-checkpoint",
    version: "0.1.0 development checkpoint",
    title: "IPXEase 0.1.0 development checkpoint (draft)",
    summary:
      "A draft editorial record of retained native evidence through private Build 97. It is not a public release or broad compatibility statement.",
    status: "draft",
    releaseDate: null,
    sourcePath: "content/release-notes/0.1.0-development-checkpoint.draft.mdx",
    claimIds: [
      "claim-native-macos-app",
      "claim-release-brand-identity",
      "claim-proxydhcp-router-authority",
      "claim-explicit-service-control",
      "claim-private-universal-host-package",
      "claim-ubuntu-q1-qualified",
      "claim-windows-q2-qualified",
      "claim-public-download-available",
      "claim-signed-notarised-public-release",
      "claim-broad-client-compatibility",
    ],
    evidenceIds: [
      "evidence-owner-brand-name",
      "evidence-native-consolidated-status",
      "evidence-native-release-checkpoint",
      "evidence-native-known-limitations",
      "evidence-native-build97-private-package",
      "evidence-native-q1-q2-completion",
      "evidence-native-supported-image-matrix",
      "evidence-native-current-known-limitations",
    ],
    knownLimitationIds: [
      "release-public-artifact-unapproved",
      "release-macos-support-range-unapproved",
      "release-client-paths-evidence-bounded",
    ],
    knownLimitations: [
      "The private Build 97 package is ad-hoc signed; no signed and notarised public artifact is approved.",
      "The private package contains arm64 and x86_64 binaries, but Intel-host acceptance and an exact public macOS support range remain open.",
      "Only the named Ubuntu and Windows QEMU UEFI routes are qualified; physical clients, broader Linux, legacy BIOS and Secure Boot remain open.",
    ],
    seo: {
      title: "IPXEase 0.1.0 development checkpoint (draft)",
      description: "Unpublished draft based on local native development evidence.",
      index: false,
    },
  },
]);

export const releaseSeoMetadata = z
  .strictObject({
    download: z.strictObject({
      title: nonEmptyStringSchema,
      description: nonEmptyStringSchema,
      canonicalPath: z.literal("/download"),
    }),
    releaseNotes: z.strictObject({
      title: nonEmptyStringSchema,
      description: nonEmptyStringSchema,
      canonicalPath: z.literal("/release-notes"),
    }),
  })
  .parse({
    download: {
      title: "Download IPXEase | Release status",
      description:
        "Check IPXEase release availability, requirements, evidence and known limitations. IPXEase is currently in prelaunch.",
      canonicalPath: "/download",
    },
    releaseNotes: {
      title: "IPXEase release notes",
      description:
        "Read approved IPXEase release changes, evidence and known limitations when public versions become available.",
      canonicalPath: "/release-notes",
    },
  });

export const releaseEvidenceLabels = z
  .array(
    z.strictObject({
      evidenceId: evidenceIdSchema,
      label: nonEmptyStringSchema,
      sourceTitle: nonEmptyStringSchema,
    }),
  )
  .parse([
    {
      evidenceId: "evidence-owner-brand-name",
      label: "Owner product-name decision",
      sourceTitle: "Owner product-name decision",
    },
    {
      evidenceId: "evidence-native-consolidated-status",
      label: "Native implementation evidence",
      sourceTitle: "Canonical native project status and handoff",
    },
    {
      evidenceId: "evidence-native-known-limitations",
      label: "Known native limitations",
      sourceTitle: "Native known limitations",
    },
    {
      evidenceId: "evidence-native-release-checkpoint",
      label: "Development checkpoint",
      sourceTitle: "Native development validation checkpoint",
    },
    {
      evidenceId: "evidence-native-windows-q2-build91",
      label: "Historical Windows qualification evidence",
      sourceTitle: "Protected Windows SMB Build 91 handoff",
    },
    {
      evidenceId: "evidence-native-q1-q2-completion",
      label: "Retained Ubuntu and Windows qualification",
      sourceTitle: "Retained Q1 Linux and Q2 Windows completion record",
    },
    {
      evidenceId: "evidence-native-supported-image-matrix",
      label: "Exact qualified client routes",
      sourceTitle: "Current supported image matrix",
    },
    {
      evidenceId: "evidence-native-current-known-limitations",
      label: "Current native limitations",
      sourceTitle: "Current native known limitations",
    },
    {
      evidenceId: "evidence-native-build97-private-package",
      label: "Private universal Build 97 package",
      sourceTitle: "Build 97 private universal package record",
    },
    {
      evidenceId: "evidence-native-secure-boot-matrix",
      label: "Secure Boot — Staged / Action Required",
      sourceTitle: "Secure Boot matrix operation result",
    },
  ]);

export type ReleaseNoteQuery = {
  includeDrafts?: boolean;
  includeWithdrawn?: boolean;
};

export function listReleaseNotes(query: ReleaseNoteQuery = {}): ReleaseNoteEntry[] {
  return releaseNoteEntries.filter((entry) => {
    if (entry.status === "draft") return query.includeDrafts === true;
    if (entry.status === "withdrawn") return query.includeWithdrawn === true;
    return entry.status === "approved";
  });
}

export function getReleaseNoteBySlug(
  slug: string,
  query: ReleaseNoteQuery = {},
): ReleaseNoteEntry | null {
  return listReleaseNotes(query).find((entry) => entry.slug === slug) ?? null;
}

export function getReleaseNoteByVersion(
  versionOrSlug: string,
  query: ReleaseNoteQuery = {},
): ReleaseNoteEntry | null {
  return (
    listReleaseNotes(query).find(
      (entry) => entry.version === versionOrSlug || entry.slug === versionOrSlug,
    ) ?? null
  );
}

export const releasePublicationContentReferenceSchema = z
  .strictObject({
    releaseNotesSlug: nonEmptyStringSchema,
    knownLimitationIds: z.array(nonEmptyStringSchema).min(1),
  })
  .superRefine((reference, context) => {
    if (new Set(reference.knownLimitationIds).size !== reference.knownLimitationIds.length) {
      context.addIssue({
        code: "custom",
        message: "Manifest known-limitation IDs must be unique",
        path: ["knownLimitationIds"],
      });
    }
  });

export type ReleasePublicationContentReference = Readonly<{
  releaseNotesSlug: string;
  knownLimitationIds: readonly string[];
}>;

export type ReleasePublicationContentLedger = {
  releaseNotes: readonly ReleaseNoteEntry[];
  limitations: readonly ReviewedReleaseLimitation[];
};

export type VerifiedReleasePublicationContent = {
  releaseNote: ReleaseNoteEntry;
  knownLimitations: ReviewedReleaseLimitation[];
};

export type ReleaseContentPublicationErrorCode =
  | "invalid-reference"
  | "release-note-not-found"
  | "release-note-not-approved"
  | "limitation-not-found"
  | "limitation-not-reviewed"
  | "limitation-review-expired"
  | "limitation-not-in-release-note"
  | "release-notice-not-found"
  | "release-notice-mismatch"
  | "release-notice-not-current"
  | "release-notice-claim-unpublishable"
  | "release-notice-evidence-unpublishable";

export class ReleaseContentPublicationError extends Error {
  readonly code: ReleaseContentPublicationErrorCode;
  readonly referenceId: string;

  constructor(code: ReleaseContentPublicationErrorCode, referenceId: string, message: string) {
    super(message);
    this.name = "ReleaseContentPublicationError";
    this.code = code;
    this.referenceId = referenceId;
  }
}

export type VerifiedReleaseStateNotice = Readonly<{
  reference: ReleaseStateNoticeReference;
  notice: ReviewedReleaseStateNotice;
  claims: readonly PublicProductClaim[];
  evidence: readonly EvidenceRecord[];
}>;

const releaseEvidenceRecordById = new Map(evidenceRecords.map((record) => [record.id, record]));

export function verifyReleaseStateNotice(
  reference: ReleaseStateNoticeReference,
  at: Date = new Date(),
): VerifiedReleaseStateNotice {
  const parsedReference = releaseStateNoticeReferenceSchema.safeParse({
    noticeId: reference.noticeId,
    releaseId: reference.releaseId,
    state: reference.state,
    reasonCode: reference.reasonCode,
    effectiveAt: reference.effectiveAt,
  });
  if (!parsedReference.success || !Number.isFinite(at.getTime())) {
    throw new ReleaseContentPublicationError(
      "invalid-reference",
      reference.noticeId,
      "Release-state notice reference is invalid",
    );
  }

  const parsedNoticeId = releaseStateNoticeIdSchema.safeParse(parsedReference.data.noticeId);
  const notice = parsedNoticeId.success
    ? reviewedReleaseStateNoticeById.get(parsedNoticeId.data)
    : undefined;
  if (!notice) {
    throw new ReleaseContentPublicationError(
      "release-notice-not-found",
      parsedReference.data.noticeId,
      `Release-state notice ${parsedReference.data.noticeId} was not found`,
    );
  }
  if (
    notice.state !== parsedReference.data.state ||
    notice.reasonCode !== parsedReference.data.reasonCode
  ) {
    throw new ReleaseContentPublicationError(
      "release-notice-mismatch",
      notice.noticeId,
      `Release-state notice ${notice.noticeId} does not match the requested state and reason`,
    );
  }

  const effectiveAt = Date.parse(parsedReference.data.effectiveAt);
  const reviewedAt = Date.parse(notice.reviewedAt);
  const expiresAt = Date.parse(notice.expiresAt);
  if (effectiveAt < reviewedAt || effectiveAt > at.getTime()) {
    throw new ReleaseContentPublicationError(
      "release-notice-mismatch",
      notice.noticeId,
      `Release-state notice ${notice.noticeId} is not effective for the supplied transition time`,
    );
  }
  if (effectiveAt >= expiresAt || isExpired(notice.expiresAt, at)) {
    throw new ReleaseContentPublicationError(
      "release-notice-not-current",
      notice.noticeId,
      `Release-state notice ${notice.noticeId} review is not current`,
    );
  }

  let claims: PublicProductClaim[];
  try {
    claims = notice.claimIds.map((claimId) => selectVerifiedClaim(claimId, "download", at));
  } catch {
    throw new ReleaseContentPublicationError(
      "release-notice-claim-unpublishable",
      notice.noticeId,
      `Release-state notice ${notice.noticeId} has an unpublishable claim reference`,
    );
  }

  const evidence = notice.evidenceIds.map((evidenceId) => {
    const record = releaseEvidenceRecordById.get(evidenceId);
    if (!record || isExpired(record.expiresAt, at)) {
      throw new ReleaseContentPublicationError(
        "release-notice-evidence-unpublishable",
        notice.noticeId,
        `Release-state notice ${notice.noticeId} has an unpublishable evidence reference`,
      );
    }
    return record;
  });

  return Object.freeze({
    reference: Object.freeze({ ...parsedReference.data }),
    notice,
    claims: Object.freeze(claims),
    evidence: Object.freeze(evidence),
  });
}

export function verifyReleasePublicationContentAgainstLedger(
  ledger: ReleasePublicationContentLedger,
  reference: ReleasePublicationContentReference,
  at: Date = new Date(),
): VerifiedReleasePublicationContent {
  const parsedReference = releasePublicationContentReferenceSchema.safeParse({
    releaseNotesSlug: reference.releaseNotesSlug,
    knownLimitationIds: reference.knownLimitationIds,
  });
  if (!parsedReference.success) {
    throw new ReleaseContentPublicationError(
      "invalid-reference",
      reference.releaseNotesSlug,
      "Release publication content reference is invalid",
    );
  }

  const releaseNote = ledger.releaseNotes.find(
    (entry) => entry.slug === parsedReference.data.releaseNotesSlug,
  );
  if (!releaseNote) {
    throw new ReleaseContentPublicationError(
      "release-note-not-found",
      parsedReference.data.releaseNotesSlug,
      `Release note ${parsedReference.data.releaseNotesSlug} was not found`,
    );
  }
  if (releaseNote.status !== "approved") {
    throw new ReleaseContentPublicationError(
      "release-note-not-approved",
      releaseNote.slug,
      `Release note ${releaseNote.slug} is not approved`,
    );
  }

  const limitationById = new Map(
    ledger.limitations.map((limitation) => [limitation.id, limitation]),
  );
  const knownLimitations = parsedReference.data.knownLimitationIds.map((limitationId) => {
    const parsedId = releaseLimitationIdSchema.safeParse(limitationId);
    const limitation = parsedId.success ? limitationById.get(parsedId.data) : undefined;
    if (!limitation) {
      throw new ReleaseContentPublicationError(
        "limitation-not-found",
        limitationId,
        `Release limitation ${limitationId} was not found`,
      );
    }
    if (limitation.reviewStatus !== "reviewed") {
      throw new ReleaseContentPublicationError(
        "limitation-not-reviewed",
        limitation.id,
        `Release limitation ${limitation.id} is not reviewed`,
      );
    }
    if (isExpired(limitation.expiresAt, at)) {
      throw new ReleaseContentPublicationError(
        "limitation-review-expired",
        limitation.id,
        `Release limitation ${limitation.id} review expired at ${limitation.expiresAt}`,
      );
    }
    if (!releaseNote.knownLimitationIds.includes(limitation.id)) {
      throw new ReleaseContentPublicationError(
        "limitation-not-in-release-note",
        limitation.id,
        `Release note ${releaseNote.slug} does not declare limitation ${limitation.id}`,
      );
    }
    return limitation;
  });

  return { releaseNote, knownLimitations };
}

export function verifyReleasePublicationContent(
  reference: ReleasePublicationContentReference,
  at: Date = new Date(),
): VerifiedReleasePublicationContent {
  return verifyReleasePublicationContentAgainstLedger(
    {
      releaseNotes: releaseNoteEntries,
      limitations: reviewedReleaseLimitations,
    },
    reference,
    at,
  );
}

export type CurrentReleasePresentation = {
  state: "prelaunch";
  statusLabel: string;
  headline: string;
  summary: string;
  cta: ReleaseCta;
  ctaEnabled: false;
  ctaOperationalStatus: "pending-double-opt-in-integration";
  downloadAvailable: false;
  approvedRelease: null;
  prelaunchStripText: string;
  prelaunchDetail: string;
  claimIds: string[];
};

export function getCurrentReleasePresentation(): CurrentReleasePresentation {
  return {
    state: currentReleaseState.state,
    statusLabel: releaseDownloadCopy.statusLabel,
    headline: releaseDownloadCopy.headline,
    summary: releaseDownloadCopy.summary,
    cta: releaseDownloadCopy.primaryCta,
    ctaEnabled: false,
    ctaOperationalStatus: currentReleaseState.mailingActionStatus,
    downloadAvailable: false,
    approvedRelease: null,
    prelaunchStripText: prelaunchStripCopy.text,
    prelaunchDetail: prelaunchStripCopy.detail,
    claimIds: [
      ...currentReleaseState.claimIds,
      "claim-private-universal-host-package",
      "claim-release-brand-identity",
      "claim-signed-notarised-public-release",
    ],
  };
}

export function selectReleaseApprovedClaims(at: Date = new Date()): PublicProductClaim[] {
  return ["claim-release-prelaunch"].map((claimId) => selectVerifiedClaim(claimId, "download", at));
}

export function resolveReleaseCta(
  state: ReleaseState,
  approvedRelease: ApprovedReleaseManifest | null,
): ReleaseCta {
  if (["public_trial", "available"].includes(state) && approvedRelease === null) {
    throw new Error(`Release state ${state} requires an approved release manifest`);
  }
  if (state === "available" && approvedRelease?.state !== "available") {
    throw new Error("Available CTA requires a manifest whose state is available");
  }
  return releaseCtas[state];
}

assertClaimReferencesExist(currentReleaseState.claimIds);
assertClaimReferencesExist(prelaunchStripCopy.claimIds);
assertClaimReferencesExist(releaseDownloadCopy.claimIds);
assertClaimsAllowedForRoute(currentReleaseState.claimIds, "home");
assertClaimsAllowedForRoute(currentReleaseState.claimIds, "download");
assertClaimsAllowedForRoute(prelaunchStripCopy.claimIds, "home");
assertClaimsAllowedForRoute(releaseDownloadCopy.claimIds, "download");
for (const routeId of ["home", "product", "workflow", "download"] as const) {
  assertClaimsAllowedForRoute(getCurrentReleasePresentation().claimIds, routeId);
}
for (const entry of releaseNoteEntries) {
  assertClaimReferencesExist(entry.claimIds);
  assertClaimsAllowedForRoute(entry.claimIds, "release-note");
}
for (const limitation of reviewedReleaseLimitations) {
  assertClaimReferencesExist([limitation.claimId]);
  assertClaimsAllowedForRoute([limitation.claimId], "release-note");
}
if (reviewedReleaseStateNoticeById.size !== reviewedReleaseStateNotices.length) {
  throw new Error("Release-state notice IDs must be unique");
}
for (const notice of reviewedReleaseStateNotices) {
  assertClaimReferencesExist(notice.claimIds);
  for (const routeId of [
    "download",
    "release-notes",
    "release-note",
    "security",
    "support",
    "account-downloads",
  ] as const) {
    assertClaimsAllowedForRoute(notice.claimIds, routeId);
  }
}

const knownEvidenceIds = new Set(evidenceRecords.map((record) => record.id));
for (const label of releaseEvidenceLabels) {
  if (!knownEvidenceIds.has(label.evidenceId)) {
    throw new Error(`Unknown release evidence label ${label.evidenceId}`);
  }
}
for (const entry of releaseNoteEntries) {
  for (const evidenceId of entry.evidenceIds) {
    if (!knownEvidenceIds.has(evidenceId)) {
      throw new Error(`Release note ${entry.slug} references unknown evidence ${evidenceId}`);
    }
  }
}
for (const limitation of reviewedReleaseLimitations) {
  for (const evidenceId of limitation.evidenceIds) {
    if (!knownEvidenceIds.has(evidenceId)) {
      throw new Error(
        `Release limitation ${limitation.id} references unknown evidence ${evidenceId}`,
      );
    }
  }
}
for (const notice of reviewedReleaseStateNotices) {
  for (const evidenceId of notice.evidenceIds) {
    if (!knownEvidenceIds.has(evidenceId)) {
      throw new Error(
        `Release-state notice ${notice.noticeId} references unknown evidence ${evidenceId}`,
      );
    }
  }
}
