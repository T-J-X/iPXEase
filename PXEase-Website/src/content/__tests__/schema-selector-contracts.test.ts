import { describe, expect, it } from "vitest";

// cspell:ignore diskimage

import {
  claimRecords,
  evidenceRecords,
  productClaimSchema,
  selectClaimDisclosure,
  selectClaimDisclosuresForRoute,
  selectVerifiedClaim,
  selectVerifiedClaimFromLedger,
  type ClaimPublicationError,
  type EvidenceRecord,
} from "../claims";
import { errorStateCopy, pageCopyBriefs, publicProductContext } from "../copy";
import { homePageContent, homePageErrorContent, homePageLoadingContent } from "../home";
import {
  getLegalDocument,
  legalDocumentSchema,
  legalDocuments,
  listApprovedLegalDocuments,
} from "../legal";
import {
  getApprovedMediaForRoute,
  getMediaPresentationForRoute,
  getProductMedia,
  getProductMediaByChapter,
  getScreenshotPlaceholder,
  productMediaManifest,
  productMediaSchema,
  productScreenshotPlaceholders,
} from "../media";
import {
  getPricingOffers,
  getPricingPlan,
  getPublishablePlanRights,
  pricingPlans,
} from "../pricing";
import {
  productFeatureTruth,
  productRequirements,
  productStatement,
  selectProductCapabilities,
  selectProductLimitations,
} from "../product";
import {
  approvedReleaseCompatibilitySchema,
  approvedReleaseManifestSchema,
  getReleaseNoteBySlug,
  getReleaseNoteByVersion,
  getReviewedReleaseLimitation,
  getReviewedReleaseStateNotice,
  listReleaseNotes,
  releaseNoteEntries,
  releaseNoteEntrySchema,
  releasePublicationContentReferenceSchema,
  reviewedReleaseLimitations,
  reviewedReleaseStateNoticeSchema,
  reviewedReleaseStateNotices,
  resolveReleaseCta,
  selectReleaseApprovedClaims,
  verifyReleasePublicationContentAgainstLedger,
  verifyReleaseStateNotice,
  type ApprovedReleaseManifest,
  type ReleaseNoteEntry,
  type ReleaseStateNoticeReference,
} from "../releases";
import { getRoute, resolveRoutePath } from "../routes";
import { getReleaseNoteMetadata, getRouteMetadata } from "../seo";
import { getWorkflowStage, workflowIntroduction, workflowLedger } from "../workflow";

const FREEZE_TIME = new Date("2026-08-30T13:00:00+01:00");
const NOTICE_FREEZE_TIME = new Date("2026-08-29T12:00:00+01:00");

function requireFixture<T>(fixture: T | undefined, name: string): T {
  if (!fixture) throw new Error(`Missing ${name} fixture`);
  return fixture;
}

function expectClaimError(action: () => unknown, code: ClaimPublicationError["code"]): void {
  expect(action).toThrowError(
    expect.objectContaining<Partial<ClaimPublicationError>>({
      code,
    }),
  );
}

function approvedReleaseFixture(
  state: ApprovedReleaseManifest["state"] = "available",
): ApprovedReleaseManifest {
  return approvedReleaseManifestSchema.parse({
    version: "1.0.0-test-only",
    buildVersion: "100.2",
    state,
    publishedAt: "2026-08-29",
    compatibility: { macOS: { minimum: "15.0.0", maximum: "27.0.0" } },
    architectures: ["arm64"],
    artifactObjectVersionId: "test-only-object-version",
    artifactSizeBytes: 1,
    artifactSha256: "a".repeat(64),
    artifactContentType: "application/x-apple-diskimage",
    appleTeamIdentity: "test-only-team",
    notarisationEvidence: "test-only-notarisation-evidence",
    releaseNotesSlug: "test-only-approved-note",
    knownLimitationIds: ["release-public-artifact-unapproved"],
    minimumEntitlement: "test-only-product-key",
    approvedBy: "test-only-reviewer",
    approvalDate: "2026-08-29",
    rollbackPredecessor: null,
    gates: {
      hash: "passed",
      signing: "passed",
      notarisation: "passed",
      malwareScan: "passed",
      cleanInstallAndLaunch: "passed",
    },
  });
}

function approvedReleaseNoteFixture(): ReleaseNoteEntry {
  const draft = requireFixture(releaseNoteEntries.at(0), "release-note");
  return releaseNoteEntrySchema.parse({
    ...draft,
    status: "approved",
    releaseDate: "2026-08-29",
    seo: { ...draft.seo, index: true },
  });
}

describe("claim schema and selector boundaries", () => {
  it("rejects contradictory status and disclosure combinations", () => {
    const verified = requireFixture(
      claimRecords.find((claim) => claim.status === "verified"),
      "verified claim",
    );
    const unavailable = requireFixture(
      claimRecords.find((claim) => claim.status === "unavailable"),
      "unavailable claim",
    );

    expect(productClaimSchema.safeParse({ ...verified, disclosure: "limitation" }).success).toBe(
      false,
    );
    expect(productClaimSchema.safeParse({ ...unavailable, disclosure: "capability" }).success).toBe(
      false,
    );
  });

  it("distinguishes unknown, route-disallowed, non-verified and invalid-disclosure claims", () => {
    expect.hasAssertions();
    expectClaimError(
      () => selectVerifiedClaim("claim-does-not-exist", "home", FREEZE_TIME),
      "claim-not-found",
    );
    expectClaimError(
      () => selectVerifiedClaim("claim-native-macos-app", "account", FREEZE_TIME),
      "route-not-allowed",
    );
    expectClaimError(
      () =>
        selectVerifiedClaimFromLedger(
          { claims: claimRecords, evidence: evidenceRecords },
          "claim-public-download-available",
          "download",
          FREEZE_TIME,
        ),
      "claim-not-verified",
    );
    expectClaimError(
      () => selectClaimDisclosure("claim-native-macos-app", "home", FREEZE_TIME),
      "invalid-disclosure",
    );
  });

  it("rejects expired evidence and resolves official evidence URLs from a test ledger", () => {
    const sourceClaim = requireFixture(
      claimRecords.find((claim) => claim.id === "claim-native-macos-app"),
      "native claim",
    );
    const sourceEvidence = requireFixture(
      evidenceRecords.find((record) => record.id === sourceClaim.evidenceIds[0]),
      "native evidence",
    );
    const expiredEvidence = {
      ...sourceEvidence,
      expiresAt: "2026-08-29T11:59:59+01:00",
    };

    expectClaimError(
      () =>
        selectVerifiedClaimFromLedger(
          { claims: [sourceClaim], evidence: [expiredEvidence] },
          sourceClaim.id,
          "home",
          FREEZE_TIME,
        ),
      "evidence-expired",
    );

    const officialEvidence: EvidenceRecord = {
      ...sourceEvidence,
      id: "evidence-test-only-official-web",
      title: "Test-only official web evidence",
      authority: "official-guidance",
      location: {
        kind: "official-web",
        url: "https://example.com/test-only-official-evidence",
      },
      sourceRevision: null,
    };
    const officialClaim = {
      ...sourceClaim,
      evidenceIds: [officialEvidence.id],
    };
    const selected = selectVerifiedClaimFromLedger(
      { claims: [officialClaim], evidence: [officialEvidence] },
      officialClaim.id,
      "home",
      FREEZE_TIME,
    );
    expect(selected.evidencePaths).toEqual([
      officialEvidence.location.kind === "official-web" ? officialEvidence.location.url : "",
    ]);
  });

  it("lists only route-approved limitation or roadmap disclosures", () => {
    const disclosures = selectClaimDisclosuresForRoute("home", FREEZE_TIME);

    expect(disclosures.length).toBeGreaterThan(0);
    expect(
      disclosures.every(
        (claim) =>
          claim.status !== "verified" &&
          ["limitation", "roadmap"].includes(claim.disclosure) &&
          claim.allowedRoutes.includes("home"),
      ),
    ).toBe(true);
  });
});

describe("legal schema publication boundaries", () => {
  it("accepts a complete test-only approval and rejects each missing approval condition", () => {
    const draft = requireFixture(legalDocuments.at(0), "legal document");
    const completeApproval = {
      ...draft,
      status: "approved",
      effectiveDate: "2026-08-29",
      lastReviewedDate: "2026-08-29",
      nextReviewDate: "2026-09-29",
      qualifiedApprover: {
        name: "Test-only reviewer",
        role: "Qualified reviewer",
        qualification: "Test fixture qualification",
        approvedAt: "2026-08-29",
      },
    };

    expect(legalDocumentSchema.safeParse(completeApproval).success).toBe(true);
    for (const missingDate of ["effectiveDate", "lastReviewedDate", "nextReviewDate"] as const) {
      expect(
        legalDocumentSchema.safeParse({
          ...completeApproval,
          [missingDate]: null,
        }).success,
      ).toBe(false);
    }
    expect(
      legalDocumentSchema.safeParse({
        ...completeApproval,
        qualifiedApprover: null,
      }).success,
    ).toBe(false);
    expect(
      legalDocumentSchema.safeParse({
        ...draft,
        qualifiedApprover: completeApproval.qualifiedApprover,
      }).success,
    ).toBe(false);
  });

  it("fails closed for unknown registry keys and publishes no draft records", () => {
    expect(() => Reflect.apply(getLegalDocument, undefined, ["unknown"])).toThrow(
      "Unknown legal document unknown",
    );
    expect(listApprovedLegalDocuments(FREEZE_TIME)).toEqual([]);
  });
});

describe("media schema and selector boundaries", () => {
  const preview = requireFixture(productMediaManifest.at(0), "product preview");
  const reviewedScreenshot = {
    ...preview,
    id: "media-test-screenshot",
    chapterId: "chapter-test-screenshot",
    kind: "verified-screenshot",
    approvalScope: "screenshot-and-caption",
    diagram: null,
    sourcePath: "content/media/test-only.png",
    nativeVersion: "test-only-native-version",
    reviewStatus: "reviewed",
  } as const;

  it("enforces conceptual preview scope and every verified-screenshot prerequisite", () => {
    expect(
      productMediaSchema.safeParse({
        ...preview,
        approvalScope: "screenshot-and-caption",
      }).success,
    ).toBe(false);
    expect(productMediaSchema.safeParse(reviewedScreenshot).success).toBe(true);

    const invalidScreenshots = [
      { ...reviewedScreenshot, approvalScope: "concept-only" },
      { ...reviewedScreenshot, sourcePath: null },
      { ...reviewedScreenshot, nativeVersion: null },
      {
        ...reviewedScreenshot,
        reviewStatus: "placeholder",
        reviewedAt: null,
        expiresAt: null,
      },
    ];
    expect(invalidScreenshots.every((item) => !productMediaSchema.safeParse(item).success)).toBe(
      true,
    );
  });

  it("requires both review timestamps and forbids them on unreviewed media", () => {
    expect(productMediaSchema.safeParse({ ...preview, reviewedAt: null }).success).toBe(false);
    expect(productMediaSchema.safeParse({ ...preview, expiresAt: null }).success).toBe(false);
    expect(
      productMediaSchema.safeParse({
        ...preview,
        reviewStatus: "placeholder",
        reviewedAt: null,
        expiresAt: null,
      }).success,
    ).toBe(true);
    expect(
      productMediaSchema.safeParse({
        ...preview,
        reviewStatus: "placeholder",
        expiresAt: null,
      }).success,
    ).toBe(false);
    expect(
      productMediaSchema.safeParse({
        ...preview,
        reviewStatus: "expired",
        reviewedAt: null,
      }).success,
    ).toBe(false);
  });

  it("resolves known records and fails closed for unknown records or placements", () => {
    expect(getProductMedia(preview.id)).toBe(preview);
    expect(getProductMediaByChapter(preview.chapterId)).toBe(preview);
    expect(() => getProductMedia("media-does-not-exist")).toThrow("Unknown product media");
    expect(() => getProductMediaByChapter("chapter-does-not-exist")).toThrow(
      "Unknown product media chapter",
    );
    expect(getApprovedMediaForRoute("/", "unknown-placement", FREEZE_TIME)).toBeNull();
    expect(getMediaPresentationForRoute("/", "home-primary", FREEZE_TIME)).toMatchObject({
      status: "approved",
      media: { id: preview.id },
    });
  });

  it("freezes the conceptual workflow classification and reviewed labels", () => {
    expect(preview).toMatchObject({
      title: "Product preview · conceptual workflow",
      kind: "product-preview",
      approvalScope: "concept-only",
      sourcePath: null,
      diagram: {
        classification: "Product preview · conceptual workflow",
        nodeLabels: [
          "Source media",
          "Classification + provenance",
          "Managed material",
          "Boot profile",
          "Mac host · IPXEase control plane",
          "Existing router · DHCP lease authority",
          "x86 PC client · BIOS/UEFI boot request",
          "Session evidence",
          "Stop + reconcile",
        ],
        edgeLabels: [
          "DHCP lease",
          "ProxyDHCP boot metadata",
          "iPXE bootstrap",
          "Managed TFTP/HTTP delivery",
          "Admitted Windows session · authenticated SMB 2/3 · read-only",
          "Discovery · iPXE · transfer · setup · outcome",
        ],
      },
    });
  });

  it("keeps native screenshot targets unavailable until exact capture approval", () => {
    expect(productScreenshotPlaceholders).toHaveLength(7);
    expect(
      productScreenshotPlaceholders.every(
        (item) =>
          item.availability === "unavailable" &&
          item.reviewStatus === "placeholder" &&
          item.sourcePath === null &&
          item.nativeVersion === null &&
          !productMediaManifest.some((media) => media.id === item.id),
      ),
    ).toBe(true);
    expect(getScreenshotPlaceholder("media-screenshot-source-library")).toMatchObject({
      label: "Source library",
      nativeSurfacePaths: ["Sources/PXEStudioApp/StudioImageLibraryView.swift"],
    });
    expect(() => getScreenshotPlaceholder("media-does-not-exist")).toThrow(
      "Unknown screenshot placeholder",
    );
    expect(productMediaManifest[0]?.caption).toBe(
      "Windows + Linux silhouettes · route alternatives, not simultaneous clients or fleet evidence. Product preview · conceptual workflow, not a verified screenshot.",
    );
  });
});

describe("release schema and publication boundaries", () => {
  it("compares optional, equal, minor and patch macOS compatibility bounds", () => {
    const cases = [
      { macOS: { minimum: "15.0.0" } },
      { macOS: { minimum: "15.0.0", maximum: "15.0.0" } },
      { macOS: { minimum: "15.1.0", maximum: "15.2.0" } },
      { macOS: { minimum: "15.1.1", maximum: "15.1.2" } },
    ];

    expect(
      cases.every((value) => approvedReleaseCompatibilitySchema.safeParse(value).success),
    ).toBe(true);
  });

  it("enforces release-state notice identity, review order and unique references", () => {
    const notice = requireFixture(reviewedReleaseStateNotices.at(0), "release-state notice");
    const invalidNotices = [
      { ...notice, state: "recalled" },
      { ...notice, reasonCode: "rollback_required" },
      { ...notice, expiresAt: notice.reviewedAt },
      { ...notice, claimIds: [notice.claimIds[0], notice.claimIds[0]] },
      {
        ...notice,
        evidenceIds: [notice.evidenceIds[0], notice.evidenceIds[0]],
      },
    ];

    expect(
      invalidNotices.every((item) => !reviewedReleaseStateNoticeSchema.safeParse(item).success),
    ).toBe(true);
  });

  it("rejects invalid, not-yet-reviewed and expired notice lookups", () => {
    const noticeId = "notice-release-paused-verification-review";

    expect(getReviewedReleaseStateNotice(noticeId, new Date("invalid"))).toBeNull();
    expect(
      getReviewedReleaseStateNotice(noticeId, new Date("2026-08-29T11:59:59+01:00")),
    ).toBeNull();
    expect(
      getReviewedReleaseStateNotice(noticeId, new Date("2026-09-30T00:00:00+01:00")),
    ).toBeNull();
    expect(getReviewedReleaseLimitation("unknown-limitation", FREEZE_TIME)).toBeNull();
  });

  it("rejects invalid, premature and future release-state notice references", () => {
    const reference = {
      noticeId: "notice-release-paused-verification-review",
      releaseId: "release-1.0.0",
      state: "paused",
      reasonCode: "verification_review",
      effectiveAt: "2026-08-29T12:00:00+01:00",
    } as const satisfies ReleaseStateNoticeReference;

    expect(() =>
      verifyReleaseStateNotice({ ...reference, effectiveAt: "invalid-date" }, NOTICE_FREEZE_TIME),
    ).toThrow(/reference is invalid/);
    expect(() => verifyReleaseStateNotice(reference, new Date("invalid"))).toThrow(
      /reference is invalid/,
    );
    expect(() =>
      verifyReleaseStateNotice(
        { ...reference, effectiveAt: "2026-08-29T11:59:59+01:00" },
        NOTICE_FREEZE_TIME,
      ),
    ).toThrow(/not effective/);
    expect(() =>
      verifyReleaseStateNotice(
        { ...reference, effectiveAt: "2026-08-29T12:00:01+01:00" },
        NOTICE_FREEZE_TIME,
      ),
    ).toThrow(/not effective/);
  });

  it("enforces approved release-note dates, indexing, unique IDs and reviewed copy", () => {
    const draft = requireFixture(releaseNoteEntries.at(0), "release note");
    const approved = approvedReleaseNoteFixture();

    expect(releaseNoteEntrySchema.safeParse({ ...approved, releaseDate: null }).success).toBe(
      false,
    );
    expect(
      releaseNoteEntrySchema.safeParse({
        ...approved,
        seo: { ...approved.seo, index: false },
      }).success,
    ).toBe(false);
    expect(
      releaseNoteEntrySchema.safeParse({
        ...draft,
        seo: { ...draft.seo, index: true },
      }).success,
    ).toBe(false);
    expect(
      releaseNoteEntrySchema.safeParse({
        ...draft,
        knownLimitationIds: [draft.knownLimitationIds[0], draft.knownLimitationIds[0]],
        knownLimitations: [draft.knownLimitations[0], draft.knownLimitations[0]],
      }).success,
    ).toBe(false);
    expect(
      releaseNoteEntrySchema.safeParse({
        ...draft,
        knownLimitations: draft.knownLimitations.slice(0, 1),
      }).success,
    ).toBe(false);
    expect(
      releaseNoteEntrySchema.safeParse({
        ...draft,
        knownLimitations: ["Changed test-only copy", ...draft.knownLimitations.slice(1)],
      }).success,
    ).toBe(false);
  });

  it("looks up only explicitly included draft release notes by slug or version", () => {
    const draft = requireFixture(releaseNoteEntries.at(0), "release note");

    expect(getReleaseNoteBySlug(draft.slug)).toBeNull();
    expect(getReleaseNoteBySlug(draft.slug, { includeDrafts: true })).toBe(draft);
    expect(getReleaseNoteByVersion(draft.version, { includeDrafts: true })).toBe(draft);
    expect(getReleaseNoteByVersion(draft.slug, { includeDrafts: true })).toBe(draft);
    expect(getReleaseNoteByVersion("unknown", { includeDrafts: true })).toBeNull();
    expect(listReleaseNotes({ includeWithdrawn: true })).toEqual([]);
  });

  it("rejects duplicate and missing release publication references", () => {
    const approved = approvedReleaseNoteFixture();
    const limitationId = approved.knownLimitationIds[0];
    if (!limitationId) throw new Error("Missing release limitation ID");

    expect(
      releasePublicationContentReferenceSchema.safeParse({
        releaseNotesSlug: approved.slug,
        knownLimitationIds: [limitationId, limitationId],
      }).success,
    ).toBe(false);
    expect(() =>
      verifyReleasePublicationContentAgainstLedger(
        { releaseNotes: [approved], limitations: reviewedReleaseLimitations },
        {
          releaseNotesSlug: approved.slug,
          knownLimitationIds: [limitationId, limitationId],
        },
        FREEZE_TIME,
      ),
    ).toThrow(/reference is invalid/);
    expect(() =>
      verifyReleasePublicationContentAgainstLedger(
        { releaseNotes: [], limitations: reviewedReleaseLimitations },
        { releaseNotesSlug: approved.slug, knownLimitationIds: [limitationId] },
        FREEZE_TIME,
      ),
    ).toThrow(/was not found/);
  });

  it("rejects limitations not declared by a test-only approved release note", () => {
    const approved = approvedReleaseNoteFixture();
    const firstLimitation = requireFixture(reviewedReleaseLimitations.at(0), "first limitation");
    const secondLimitation = requireFixture(reviewedReleaseLimitations.at(1), "second limitation");
    const narrowNote = releaseNoteEntrySchema.parse({
      ...approved,
      knownLimitationIds: [firstLimitation.id],
      knownLimitations: [firstLimitation.copy],
    });
    expect(() =>
      verifyReleasePublicationContentAgainstLedger(
        { releaseNotes: [narrowNote], limitations: reviewedReleaseLimitations },
        {
          releaseNotesSlug: narrowNote.slug,
          knownLimitationIds: [secondLimitation.id],
        },
        FREEZE_TIME,
      ),
    ).toThrow(/does not declare/);
  });

  it("selects the reviewed release claim and requires matching manifests for gated CTAs", () => {
    const availableManifest = approvedReleaseFixture("available");
    const pausedManifest = approvedReleaseFixture("paused");

    expect(selectReleaseApprovedClaims(FREEZE_TIME).map((claim) => claim.id)).toEqual([
      "claim-release-prelaunch",
    ]);
    expect(resolveReleaseCta("prelaunch", null).state).toBe("prelaunch");
    expect(resolveReleaseCta("public_trial", availableManifest).state).toBe("public_trial");
    expect(() => resolveReleaseCta("available", pausedManifest)).toThrow(
      /manifest whose state is available/,
    );
    expect(resolveReleaseCta("available", availableManifest).routeId).toBe("account-downloads");
  });
});

describe("route, pricing and assembled copy selectors", () => {
  it("resolves safe route parameters and rejects missing or unsafe values", () => {
    expect(getRoute("home").path).toBe("/");
    expect(() => Reflect.apply(getRoute, undefined, ["unknown"])).toThrow("Unknown content route");
    expect(resolveRoutePath("release-note", { version: "1.0.0" })).toBe("/release-notes/1.0.0");
    expect(() => resolveRoutePath("release-note")).toThrow("Missing or unsafe route parameter");
    expect(() => resolveRoutePath("release-note", { version: "unsafe/value" })).toThrow(
      "Missing or unsafe route parameter",
    );
  });

  it("returns plan-specific rights and all three pricing views", () => {
    expect(getPricingPlan("personal")).toBe(pricingPlans.personal);
    expect(
      getPublishablePlanRights("personal").every((right) => right.delivery === "included"),
    ).toBe(true);
    expect(getPublishablePlanRights("business")).toEqual([]);
    expect(getPricingOffers("pricing-full")).toHaveLength(4);
    expect(getPricingOffers("business-summary").map((offer) => offer.id)).toEqual(["business"]);
  });

  it("resolves product and workflow selectors and rejects an unknown workflow stage", () => {
    expect(selectProductCapabilities(FREEZE_TIME).length).toBeGreaterThan(0);
    expect(selectProductLimitations(FREEZE_TIME).length).toBeGreaterThan(0);
    expect(getWorkflowStage("discover").order).toBe(1);
    expect(() => Reflect.apply(getWorkflowStage, undefined, ["unknown"])).toThrow(
      "Unknown workflow stage",
    );
    expect(productStatement.headline).toBe(
      "The network-boot stack, made operable from one native Mac app.",
    );
    expect(productFeatureTruth.map((feature) => feature.label)).toEqual([
      "A Swift-native control plane",
      "Boot profiles",
      "Signed recipe packs",
      "Several choices in one sealed generation",
      "Reuse prepared material and profiles",
      "Attended or unattended Windows setup",
      "Protected SMB delivery",
      "Windows Setup requirement overrides",
      "Create a local administrator",
      "Bring your own Windows driver sources",
    ]);
    expect(productFeatureTruth.find((feature) => feature.id.includes("overrides"))?.boundary).toBe(
      "Enabling one weakens a setup guardrail; it does not prove installation success, hardware compatibility or support. These settings bypass Windows Setup eligibility checks; they do not enable firmware Secure Boot or make Secure Boot supported.",
    );
    expect(
      productFeatureTruth.find((feature) => feature.id.includes("recipe-packs")),
    ).toMatchObject({
      body: "A recipe pack declares its source and release range, firmware policy, required boot files, typed boot arguments, delivery strategy and bounded preparation rules. Packs are signed, declarative and versioned; IPXEase verifies canonical content, signer trust and immutable versions before activation, with rollback to a previously trusted version.",
      boundary: "A valid pack does not qualify a client route.",
    });
    expect(
      productFeatureTruth.find((feature) => feature.id.includes("attended-unattended"))?.body,
    ).toBe(
      "For the qualified Windows route, choose attended setup or a generated unattended answer file. Both modes passed the retained protected-SMB QEMU UEFI qualification for the named Windows 11 image.",
    );
    expect(productRequirements.heading).toBe("What has been proven");
    expect(workflowIntroduction.headline).toBe(
      "Keep prepared material. Publish a sealed generation.",
    );
    expect(workflowLedger.map((stage) => stage.title)).toEqual([
      "Inspect and classify",
      "Prepare managed material",
      "Preflight and start",
      "Follow the session",
      "Stop and reconcile",
    ]);
  });

  it("keeps page briefs and Home loading and failure copy source-owned", () => {
    expect(pageCopyBriefs.map((brief) => brief.routeId)).toEqual(
      expect.arrayContaining(["home", "product", "workflow", "pricing", "business"]),
    );
    expect(errorStateCopy.notFound.actions).toContain("home");
    expect(publicProductContext).toMatchObject({
      heading: "A Swift-native Mac control plane for network boot.",
      boundaries: [{ id: "service" }, { id: "network" }, { id: "qualification" }],
      claimIds: expect.arrayContaining([
        "claim-swift-native-control-plane",
        "claim-mac-host-x86-client-boundary",
        "claim-proxydhcp-router-authority",
      ]),
    });
    expect(homePageContent.hero).toMatchObject({
      eyebrow: "Windows + Linux network boot from macOS",
      headline: "Turn a Mac into a network-boot control room.",
      summary:
        "Prepare Windows and Linux media, define controlled boot profiles, start services deliberately, and follow each x86 PC from firmware discovery to install outcome—while your router keeps DHCP lease authority.",
      supportingTruth: "Start, Stop and cleanup stay explicit.",
    });
    expect(homePageContent.primaryCta).toEqual({
      label: "See the workflow",
      routeId: "workflow",
    });
    expect(homePageContent.secondaryCta).toEqual({
      label: "Explore the product",
      routeId: "product",
    });
    expect(homePageLoadingContent.preserveLayout).toBe(true);
    expect(homePageErrorContent.fallbackRouteId).toBe("support");
  });

  it("derives draft and approved release-note metadata without changing the registry", () => {
    const draft = requireFixture(releaseNoteEntries.at(0), "release note");
    const approved = approvedReleaseNoteFixture();

    expect(getRouteMetadata("product").routeId).toBe("product");
    expect(getReleaseNoteMetadata(draft)).toMatchObject({
      canonical: null,
      robots: { index: false, follow: false },
    });
    expect(getReleaseNoteMetadata(approved)).toMatchObject({
      canonical: `https://pxease.com/release-notes/${approved.slug}`,
      robots: { index: true, follow: true },
    });
  });
});
