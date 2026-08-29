import { z } from "zod";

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
    description:
      "Private beta access is eligibility-based and does not imply a public download.",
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
    routeId: "download",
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

export const approvedReleaseManifestSchema = z
  .object({
    version: nonEmptyStringSchema,
    build: z.number().int().positive(),
    state: z.enum(["available", "paused", "recalled"]),
    publishedAt: isoDateSchema,
    supportedMacos: nonEmptyStringSchema,
    architectures: z.array(z.enum(["arm64", "x86_64"])).min(1),
    artifactObjectVersionId: nonEmptyStringSchema,
    artifactSizeBytes: z.number().int().positive(),
    artifactSha256: z.string().regex(/^[a-f0-9]{64}$/),
    artifactContentType: z.literal("application/octet-stream"),
    appleTeamIdentity: nonEmptyStringSchema,
    notarisationEvidence: nonEmptyStringSchema,
    releaseNoteSlug: nonEmptyStringSchema,
    minimumEntitlement: nonEmptyStringSchema,
    approvedBy: nonEmptyStringSchema,
    approvalDate: isoDateSchema,
    rollbackPredecessor: nonEmptyStringSchema.nullable(),
    gates: releaseGateSchema,
  })
  .strict();

export type ApprovedReleaseManifest = z.infer<typeof approvedReleaseManifestSchema>;

// No public candidate has passed the release gates. This remains null until W26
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
    requirementLabel: "A future release must bind the IPXEase name to its artifact identity and publish its supported macOS range, architectures, hash, signing and notarisation evidence.",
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
  return ["claim-release-prelaunch"].map((claimId) =>
    selectVerifiedClaim(claimId, "download", at),
  );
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
