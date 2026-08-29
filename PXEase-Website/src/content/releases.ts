import { z } from "zod";

// cspell:ignore diskimage

import {
  assertClaimReferencesExist,
  assertClaimsAllowedForRoute,
  evidenceRecords,
  selectVerifiedClaim,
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

export const releaseCtaSchema = z
  .object({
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
  })
  .strict();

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

const releaseGateSchema = z
  .object({
    hash: z.literal("passed"),
    signing: z.literal("passed"),
    notarisation: z.literal("passed"),
    malwareScan: z.literal("passed"),
    cleanInstallAndLaunch: z.literal("passed"),
  })
  .strict();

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

export const approvedReleaseCompatibilitySchema = z
  .object({
    macOS: z
      .object({
        minimum: threePartMacosVersionSchema,
        maximum: threePartMacosVersionSchema.optional(),
      })
      .strict()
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
  })
  .strict();

export const approvedReleaseManifestSchema = z
  .object({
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
    minimumEntitlement: nonEmptyStringSchema,
    approvedBy: nonEmptyStringSchema,
    approvalDate: isoDateSchema,
    rollbackPredecessor: nonEmptyStringSchema.nullable(),
    gates: releaseGateSchema,
  })
  .strict();

export type ApprovedReleaseManifest = z.infer<typeof approvedReleaseManifestSchema>;

// No public candidate has passed the release gates. This remains null until W18
// supplies an approved immutable manifest through its canonical producer path.
export const currentApprovedRelease: ApprovedReleaseManifest | null = null;

export const currentReleaseState = z
  .object({
    state: z.literal("prelaunch"),
    effectiveDate: isoDateSchema,
    claimIds: z.array(claimIdSchema).min(1),
    approvedRelease: z.null(),
    mailingActionStatus: z.literal("pending-double-opt-in-integration"),
  })
  .strict()
  .parse({
    state: "prelaunch",
    effectiveDate: "2026-08-29",
    claimIds: ["claim-release-prelaunch", "claim-public-download-available"],
    approvedRelease: currentApprovedRelease,
    mailingActionStatus: "pending-double-opt-in-integration",
  });

export const releaseDownloadCopy = z
  .object({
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
  .strict()
  .parse({
    eyebrow: "Release status",
    headline: "IPXEase is not available to download yet",
    summary:
      "The current native evidence is a development checkpoint, not a signed, notarised public release. Download remains blocked until an immutable manifest passes every release gate.",
    statusLabel: "Prelaunch",
    requirementLabel:
      "A future release must bind the IPXEase name to its artifact identity and publish its supported macOS range, architectures, hash, signing and notarisation evidence.",
    limitationHeading: "What is still open",
    limitationBody:
      "Broad client compatibility, Secure Boot, automated installation and the latest Windows path are not qualified for release claims.",
    primaryCta: releaseCtas.prelaunch,
    secondaryRouteId: "release-notes",
    claimIds: [
      "claim-release-prelaunch",
      "claim-release-brand-identity",
      "claim-public-download-available",
      "claim-signed-notarised-public-release",
      "claim-broad-client-compatibility",
      "claim-secure-boot-qualified",
      "claim-automated-install-qualified",
      "claim-windows-q2-qualified",
      "claim-exact-macos-release-support",
    ],
  });

export const releaseNoteStatusSchema = z.enum(["draft", "approved", "withdrawn"]);

export const reviewedReleaseLimitationSchema = z
  .object({
    id: releaseLimitationIdSchema,
    copy: nonEmptyStringSchema,
    claimId: claimIdSchema,
    evidenceIds: z.array(evidenceIdSchema).min(1),
    reviewStatus: z.literal("reviewed"),
    reviewedAt: isoDateTimeSchema,
    expiresAt: isoDateTimeSchema,
  })
  .strict();

export type ReviewedReleaseLimitation = z.infer<typeof reviewedReleaseLimitationSchema>;

export const reviewedReleaseLimitations = z.array(reviewedReleaseLimitationSchema).parse([
  {
    id: "release-public-artifact-unapproved",
    copy: "No signed, notarised public artifact is approved.",
    claimId: "claim-signed-notarised-public-release",
    evidenceIds: ["evidence-native-release-checkpoint", "evidence-native-known-limitations"],
    reviewStatus: "reviewed",
    reviewedAt: "2026-08-29T09:00:00+01:00",
    expiresAt: "2026-09-29T23:59:59+01:00",
  },
  {
    id: "release-macos-support-range-unapproved",
    copy: "No exact macOS support range is approved.",
    claimId: "claim-exact-macos-release-support",
    evidenceIds: ["evidence-native-release-checkpoint", "evidence-native-known-limitations"],
    reviewStatus: "reviewed",
    reviewedAt: "2026-08-29T09:00:00+01:00",
    expiresAt: "2026-09-29T23:59:59+01:00",
  },
  {
    id: "release-client-paths-evidence-bounded",
    copy: "Client, firmware and automated-install paths remain evidence-bounded.",
    claimId: "claim-broad-client-compatibility",
    evidenceIds: ["evidence-native-consolidated-status", "evidence-native-known-limitations"],
    reviewStatus: "reviewed",
    reviewedAt: "2026-08-29T09:00:00+01:00",
    expiresAt: "2026-09-29T23:59:59+01:00",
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

export const releaseNoteEntrySchema = z
  .object({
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
    seo: z
      .object({
        title: nonEmptyStringSchema,
        description: nonEmptyStringSchema,
        index: z.boolean(),
      })
      .strict(),
  })
  .strict()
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
      "A draft editorial record of local native foundations. It is not a public release or compatibility statement.",
    status: "draft",
    releaseDate: null,
    sourcePath: "content/release-notes/0.1.0-development-checkpoint.draft.mdx",
    claimIds: [
      "claim-native-macos-app",
      "claim-release-brand-identity",
      "claim-proxydhcp-router-authority",
      "claim-explicit-service-control",
      "claim-public-download-available",
      "claim-signed-notarised-public-release",
      "claim-broad-client-compatibility",
    ],
    evidenceIds: [
      "evidence-owner-brand-name",
      "evidence-native-consolidated-status",
      "evidence-native-release-checkpoint",
      "evidence-native-known-limitations",
    ],
    knownLimitationIds: [
      "release-public-artifact-unapproved",
      "release-macos-support-range-unapproved",
      "release-client-paths-evidence-bounded",
    ],
    knownLimitations: [
      "No signed, notarised public artifact is approved.",
      "No exact macOS support range is approved.",
      "Client, firmware and automated-install paths remain evidence-bounded.",
    ],
    seo: {
      title: "IPXEase 0.1.0 development checkpoint (draft)",
      description: "Unpublished draft based on local native development evidence.",
      index: false,
    },
  },
]);

export const releaseSeoMetadata = z
  .object({
    download: z
      .object({
        title: nonEmptyStringSchema,
        description: nonEmptyStringSchema,
        canonicalPath: z.literal("/download"),
      })
      .strict(),
    releaseNotes: z
      .object({
        title: nonEmptyStringSchema,
        description: nonEmptyStringSchema,
        canonicalPath: z.literal("/release-notes"),
      })
      .strict(),
  })
  .strict()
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
    z
      .object({
        evidenceId: evidenceIdSchema,
        label: nonEmptyStringSchema,
        sourceTitle: nonEmptyStringSchema,
      })
      .strict(),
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
      label: "Open Windows qualification evidence",
      sourceTitle: "Protected Windows SMB Build 91 handoff",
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
  .object({
    releaseNotesSlug: nonEmptyStringSchema,
    knownLimitationIds: z.array(nonEmptyStringSchema).min(1),
  })
  .strict()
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
  | "limitation-not-in-release-note";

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
    { releaseNotes: releaseNoteEntries, limitations: reviewedReleaseLimitations },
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
    claimIds: [
      ...currentReleaseState.claimIds,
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
assertClaimReferencesExist(releaseDownloadCopy.claimIds);
assertClaimsAllowedForRoute(currentReleaseState.claimIds, "home");
assertClaimsAllowedForRoute(currentReleaseState.claimIds, "download");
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
