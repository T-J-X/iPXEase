import { describe, expect, it } from "vitest";

// cspell:ignore diskimage

import {
  getApprovedLegalDocument,
  getApprovedLegalDocumentBodyReference,
  getLegalDocumentBodyReference,
  legalDocumentSchema,
  legalDocuments,
} from "../legal";
import {
  getApprovedMediaForRoute,
  getMediaPresentationForRoute,
  listReviewedScreenshots,
} from "../media";
import {
  getPricingOffers,
  paddleCataloguePlaceholders,
  pricingComparisonRows,
  pricingPlans,
  proAnnualComparison,
} from "../pricing";
import {
  approvedReleaseManifestSchema,
  currentApprovedRelease,
  currentReleaseState,
  getCurrentReleasePresentation,
  getReviewedReleaseLimitation,
  getReviewedReleaseStateNotice,
  listReleaseNotes,
  prelaunchStripCopy,
  releaseCtas,
  releaseDownloadCopy,
  releaseEvidenceLabels,
  releaseNoteEntries,
  releaseNoteEntrySchema,
  reviewedReleaseLimitations,
  reviewedReleaseStateNotices,
  resolveReleaseCta,
  verifyReleasePublicationContent,
  verifyReleasePublicationContentAgainstLedger,
  verifyReleaseStateNotice,
} from "../releases";

const FREEZE_TIME = new Date("2026-08-30T13:00:00+01:00");

describe("owner-approved pricing", () => {
  it("locks the four plan keys and source amounts", () => {
    expect(Object.keys(pricingPlans)).toEqual(["trial", "personal", "pro", "business"]);
    expect(pricingPlans.trial.fallbackPrices[0]?.amountMinor).toBe(0);
    expect(pricingPlans.personal.fallbackPrices[0]?.amountMinor).toBe(9_900);
    expect(pricingPlans.pro.fallbackPrices.map((price) => price.amountMinor)).toEqual([
      1_500, 15_000,
    ]);
    expect(pricingPlans.business.fallbackPrices[0]?.amountMinor).toBe(74_900);
    expect(Object.values(pricingPlans).every((plan) => !plan.checkoutEnabled)).toBe(true);
  });

  it("keeps the Pro annual comparison exact and source-authored", () => {
    expect(proAnnualComparison.method).toBe("source-authored-owner-decision");
    expect(proAnnualComparison.savingDisplay).toBe("£30");
    expect(proAnnualComparison.savingPercentDisplay).toBe("16.7%");
    expect(
      proAnnualComparison.monthlyEquivalentAnnualAmountMinor -
        proAnnualComparison.annualAmountMinor,
    ).toBe(proAnnualComparison.savingAmountMinor);
  });

  it("contains no live-looking Paddle identifiers", () => {
    for (const item of paddleCataloguePlaceholders) {
      for (const reference of Object.values(item.references)) {
        expect(reference.productId).toBeNull();
        expect(reference.priceId).toBeNull();
        expect(reference.productIdPlaceholder).toMatch(/^PADDLE_(SANDBOX|LIVE)_/);
        expect(reference.priceIdPlaceholder).toMatch(/^PADDLE_(SANDBOX|LIVE)_/);
      }
    }
  });

  it("does not expose planned Business rights as included", () => {
    expect(pricingPlans.business.rights.every((right) => right.delivery === "planned")).toBe(true);
  });

  it("owns the full transfer, support and procurement comparison", () => {
    const rows = new Map(pricingComparisonRows.map((row) => [row.key, row.values]));

    expect(rows.get("activation-transfers")).toEqual({
      trial: "Not specified",
      personal: "Not specified",
      pro: "Not specified",
      business: "Audited and rate-limited (planned)",
    });
    expect(rows.get("support")).toEqual({
      trial: "Not specified",
      personal: "Not specified",
      pro: "Standard email; no promised response time",
      business: "Priority handling planned; no promised response time",
    });
    expect(rows.get("procurement")).toEqual({
      trial: "Not included",
      personal: "Not included",
      pro: "Not included",
      business: "Invoice and purchase-order path (planned)",
    });
  });

  it("returns Home-safe summaries instead of full pricing-only disclosures", () => {
    const offers = getPricingOffers("home-summary");
    expect(offers).toHaveLength(4);
    expect(offers.every((offer) => offer.claimIds.length === 1)).toBe(true);
    expect(offers.every((offer) => !offer.checkoutEnabled)).toBe(true);
  });
});

describe("release and media fail-closed state", () => {
  it("keeps the current release in prelaunch with no download", () => {
    expect(currentReleaseState.state).toBe("prelaunch");
    expect(currentApprovedRelease).toBeNull();
    expect(getCurrentReleasePresentation()).toMatchObject({
      state: "prelaunch",
      ctaEnabled: false,
      ctaOperationalStatus: "pending-double-opt-in-integration",
      downloadAvailable: false,
      approvedRelease: null,
      prelaunchStripText:
        "Private R0 · Universal arm64 + x86_64 Mac binaries · Intel-host acceptance and an approved signed and notarised public download remain open.",
      prelaunchDetail:
        "The private R0 app and helper package contain arm64 and x86_64 slices. Binary architecture is not Intel-host acceptance, and the private ad-hoc package is not an approved public release.",
    });
    expect(() => resolveReleaseCta("available", null)).toThrow(
      "requires an approved release manifest",
    );
  });

  it("keeps private Build 97 identity separate from public availability", () => {
    expect(prelaunchStripCopy.text).toBe(
      "Private R0 · Universal arm64 + x86_64 Mac binaries · Intel-host acceptance and an approved signed and notarised public download remain open.",
    );
    expect(prelaunchStripCopy.detail).toContain("Binary architecture is not Intel-host acceptance");
    expect(releaseDownloadCopy.summary).toContain("private Build 97 app/helper package");
    expect(releaseDownloadCopy.limitationBody).toContain(
      "Physical clients, broader Linux, legacy BIOS, Secure Boot, Intel-host acceptance and public release remain open",
    );
    expect(
      releaseEvidenceLabels.find(
        (record) => record.evidenceId === "evidence-native-windows-q2-build91",
      )?.label,
    ).toBe("Historical Windows qualification evidence");
    expect(
      releaseEvidenceLabels.find(
        (record) => record.evidenceId === "evidence-native-build97-private-package",
      )?.label,
    ).toBe("Private universal Build 97 package");
  });

  it("freezes the W18-compatible release approval identity shape", () => {
    const approval = {
      version: "1.0.0",
      buildVersion: "100.2",
      state: "available",
      publishedAt: "2026-08-29",
      compatibility: { macOS: { minimum: "15.0.0", maximum: "27.0.0" } },
      architectures: ["arm64"],
      artifactObjectVersionId: "synthetic-object-version",
      artifactSizeBytes: 1,
      artifactSha256: "a".repeat(64),
      artifactContentType: "application/x-apple-diskimage",
      appleTeamIdentity: "synthetic-team",
      notarisationEvidence: "synthetic-notarisation-evidence",
      releaseNotesSlug: "synthetic-approved-note",
      knownLimitationIds: ["release-public-artifact-unapproved"],
      minimumEntitlement: "synthetic-product-key",
      approvedBy: "synthetic-reviewer",
      approvalDate: "2026-08-29",
      rollbackPredecessor: null,
      gates: {
        hash: "passed",
        signing: "passed",
        notarisation: "passed",
        malwareScan: "passed",
        cleanInstallAndLaunch: "passed",
      },
    };

    const parsedApproval = approvedReleaseManifestSchema.parse(approval);
    expect(parsedApproval).toMatchObject(approval);
    expect(parsedApproval.minimumEntitlement).toBe("synthetic-product-key");
    expect(() =>
      approvedReleaseManifestSchema.parse({
        ...approval,
        artifactContentType: "application/octet-stream",
      }),
    ).toThrow(/Invalid option/);
    expect(() => approvedReleaseManifestSchema.parse({ ...approval, buildVersion: 100 })).toThrow(
      /expected string/i,
    );
    expect(() =>
      approvedReleaseManifestSchema.parse({
        ...approval,
        compatibility: { macOS: { minimum: "27.0.0", maximum: "15.0.0" } },
      }),
    ).toThrow(/Maximum macOS version cannot be lower/);
  });

  it("hides draft release notes from public listing", () => {
    expect(listReleaseNotes()).toEqual([]);
    expect(listReleaseNotes({ includeDrafts: true })).toHaveLength(1);
  });

  it("routes an available release into the authenticated account download flow", () => {
    expect(releaseCtas.available).toMatchObject({
      routeId: "account-downloads",
      requiresAccount: true,
      requiresApprovedRelease: true,
    });
  });

  it("resolves only exact reviewed pause and recall notices", () => {
    const reference = {
      noticeId: "notice-release-paused-verification-review",
      releaseId: "release-1.0.0",
      state: "paused",
      reasonCode: "verification_review",
      effectiveAt: "2026-08-29T12:00:00+01:00",
    } as const;

    const verified = verifyReleaseStateNotice(reference, FREEZE_TIME);
    expect(verified.reference).toEqual(reference);
    expect(verified.notice).toMatchObject({
      state: "paused",
      reasonCode: "verification_review",
      reviewStatus: "reviewed",
      seo: { index: false },
    });
    expect(verified.claims.map((claim) => claim.id)).toEqual(["claim-paused-release-unavailable"]);
    expect(verified.evidence.map((record) => record.id)).toEqual([
      "evidence-website-routes-pricing-claims",
      "evidence-website-commerce-contract",
    ]);
    expect(getReviewedReleaseStateNotice(reference.noticeId, FREEZE_TIME)?.copy).toEqual(
      verified.notice.copy,
    );
    expect(getReviewedReleaseStateNotice("notice-release-unknown", FREEZE_TIME)).toBeNull();
  });

  it("covers both rollback dispositions and rejects mismatched or stale notice use", () => {
    const rollbackCases = [
      ["notice-release-paused-rollback-required", "paused"],
      ["notice-release-recalled-rollback-required", "recalled"],
    ] as const;

    for (const [noticeId, state] of rollbackCases) {
      expect(
        verifyReleaseStateNotice(
          {
            noticeId,
            releaseId: "release-1.0.0",
            state,
            reasonCode: "rollback_required",
            effectiveAt: "2026-08-29T12:00:00+01:00",
          },
          FREEZE_TIME,
        ).notice.state,
      ).toBe(state);
    }
    expect(reviewedReleaseStateNotices).toHaveLength(4);
    expect(reviewedReleaseStateNotices.every((notice) => !notice.seo.index)).toBe(true);
    expect(() =>
      verifyReleaseStateNotice(
        {
          noticeId: "notice-release-paused-verification-review",
          releaseId: "release-1.0.0",
          state: "recalled",
          reasonCode: "verification_review",
          effectiveAt: "2026-08-29T12:00:00+01:00",
        },
        FREEZE_TIME,
      ),
    ).toThrow(/does not match/);
    expect(() =>
      verifyReleaseStateNotice(
        {
          noticeId: "notice-release-unknown",
          releaseId: "release-1.0.0",
          state: "paused",
          reasonCode: "verification_review",
          effectiveAt: "2026-08-29T12:00:00+01:00",
        },
        FREEZE_TIME,
      ),
    ).toThrow(/was not found/);
    expect(() =>
      verifyReleaseStateNotice(
        {
          noticeId: "notice-release-paused-verification-review",
          releaseId: "release-1.0.0",
          state: "paused",
          reasonCode: "verification_review",
          effectiveAt: "2026-08-29T12:00:00+01:00",
        },
        new Date("2026-09-30T00:00:00+01:00"),
      ),
    ).toThrow(/review is not current/);
  });

  it("binds stable release-note limitation IDs to reviewed current copy", () => {
    const draft = releaseNoteEntries.at(0);
    if (!draft) throw new Error("Missing release-note fixture");

    expect(draft.knownLimitations).toEqual(
      draft.knownLimitationIds.map(
        (limitationId) => getReviewedReleaseLimitation(limitationId, FREEZE_TIME)?.copy,
      ),
    );
    expect(
      getReviewedReleaseLimitation(
        "release-public-artifact-unapproved",
        new Date("2026-10-01T00:00:00+01:00"),
      ),
    ).toBeNull();
  });

  it("fails closed while the canonical release note remains a draft", () => {
    const draft = releaseNoteEntries.at(0);
    if (!draft) throw new Error("Missing release-note fixture");

    expect(() =>
      verifyReleasePublicationContent(
        {
          releaseNotesSlug: draft.slug,
          knownLimitationIds: draft.knownLimitationIds,
        },
        FREEZE_TIME,
      ),
    ).toThrow(`Release note ${draft.slug} is not approved`);
  });

  it("verifies approved test-only release content without publishing a note", () => {
    const draft = releaseNoteEntries.at(0);
    if (!draft) throw new Error("Missing release-note fixture");
    const approvedFixture = releaseNoteEntrySchema.parse({
      ...draft,
      status: "approved",
      releaseDate: "2026-08-29",
      seo: { ...draft.seo, index: true },
    });
    const publicationReference = {
      releaseId: "synthetic-release",
      releaseNotesSlug: approvedFixture.slug,
      knownLimitationIds: approvedFixture.knownLimitationIds as readonly string[],
    } as const;

    const verified = verifyReleasePublicationContentAgainstLedger(
      {
        releaseNotes: [approvedFixture],
        limitations: reviewedReleaseLimitations,
      },
      publicationReference,
      FREEZE_TIME,
    );

    expect(verified.releaseNote.status).toBe("approved");
    expect(verified.knownLimitations.map((limitation) => limitation.id)).toEqual(
      approvedFixture.knownLimitationIds,
    );
    expect(() =>
      verifyReleasePublicationContentAgainstLedger(
        {
          releaseNotes: [approvedFixture],
          limitations: reviewedReleaseLimitations,
        },
        {
          ...publicationReference,
          knownLimitationIds: ["release-unknown-limitation"],
        },
        FREEZE_TIME,
      ),
    ).toThrow("Release limitation release-unknown-limitation was not found");
    expect(() =>
      verifyReleasePublicationContentAgainstLedger(
        {
          releaseNotes: [approvedFixture],
          limitations: reviewedReleaseLimitations,
        },
        publicationReference,
        new Date("2026-10-01T00:00:00+01:00"),
      ),
    ).toThrow(/review expired/);
  });

  it("returns the reviewed conceptual Home preview and labels its scope", () => {
    const media = getApprovedMediaForRoute("/", "home-primary", FREEZE_TIME);
    expect(media).toMatchObject({
      kind: "product-preview",
      approvalScope: "concept-only",
      sourcePath: null,
      reviewStatus: "reviewed",
      title: "Product preview · conceptual workflow",
      diagram: {
        classification: "Product preview · conceptual workflow",
        nodeLabels: expect.arrayContaining([
          "Mac host · IPXEase control plane",
          "Existing router · DHCP lease authority",
          "x86 PC client · BIOS/UEFI boot request",
        ]),
        edgeLabels: expect.arrayContaining([
          "ProxyDHCP boot metadata",
          "Admitted Windows session · authenticated SMB 2/3 · read-only",
        ]),
      },
    });
    expect(listReviewedScreenshots(FREEZE_TIME)).toEqual([]);
  });

  it("returns source-owned unavailable content after media approval expires", () => {
    expect(
      getMediaPresentationForRoute("/", "home-primary", new Date("2026-10-01T00:00:00+01:00")),
    ).toMatchObject({ status: "unavailable", media: null });
  });
});

describe("legal publication gate", () => {
  it("keeps every placeholder draft and unpublishable", () => {
    expect(legalDocuments.every((document) => document.status === "draft")).toBe(true);
    expect(legalDocuments.every((document) => document.qualifiedApprover === null)).toBe(true);
    expect(getApprovedLegalDocument("privacy", FREEZE_TIME)).toBeNull();
    expect(getApprovedLegalDocument("third-party-notices", FREEZE_TIME)).toBeNull();
    expect(getLegalDocumentBodyReference("third-party-notices")).toMatchObject({
      version: "0.0-draft.1",
      status: "draft",
      sourcePath: "content/legal/third-party-notices.draft.md",
    });
    expect(getApprovedLegalDocumentBodyReference("third-party-notices", FREEZE_TIME)).toBeNull();
  });

  it("rejects approved legal records without a named qualified approver and dates", () => {
    const draft = legalDocuments.at(0);
    if (!draft) throw new Error("Missing legal draft fixture");
    expect(() =>
      legalDocumentSchema.parse({
        ...draft,
        status: "approved",
      }),
    ).toThrow(/Approved legal documents require/);
  });
});
