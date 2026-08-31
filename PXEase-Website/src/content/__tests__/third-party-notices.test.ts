import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";

import { describe, expect, it } from "vitest";

// cspell:ignore 4bfa cde embeddedNotice ipxease

import {
  getLegalDocument,
  getLegalDocumentBodyReference,
  legalDocumentBodyReferenceSchema,
  legalDocumentSchema,
} from "../legal";
import {
  getApprovedThirdPartyNoticeBody,
  selectThirdPartyNoticePublication,
  thirdPartyNoticeBody,
  thirdPartyNoticeBodySchema,
  thirdPartyNoticeExpectedBindingSchema,
  thirdPartyNoticeInventory,
  thirdPartyNoticeInventorySchema,
  thirdPartyNoticeInventorySourceSha256,
  thirdPartyNoticePublicReferenceSchema,
  thirdPartyNoticeReleaseBindingSchema,
  thirdPartyNoticeRouteCopy,
  verifyThirdPartyNoticePublication,
  type ThirdPartyNoticePublicationInput,
} from "../third-party-notices";

const FREEZE_TIME = new Date("2026-08-30T13:00:00+01:00");
const DIGEST_A = "a".repeat(64);
const DIGEST_B = "b".repeat(64);
const DIGEST_C = "c".repeat(64);
const DIGEST_D = "d".repeat(64);
const DIGEST_E = "e".repeat(64);
const DIGEST_F = "f".repeat(64);

function sha256(source: string): string {
  return createHash("sha256").update(source).digest("hex");
}

function approvedFixture(): ThirdPartyNoticePublicationInput {
  const legalDocument = legalDocumentSchema.parse({
    ...getLegalDocument("third-party-notices"),
    status: "approved",
    effectiveDate: "2026-08-29",
    lastReviewedDate: "2026-08-29",
    nextReviewDate: "2026-09-29",
    qualifiedApprover: {
      name: "Test-only legal reviewer",
      role: "Software-licensing reviewer",
      qualification: "Test fixture qualification",
      approvedAt: "2026-08-29",
    },
  });
  const bodyReference = legalDocumentBodyReferenceSchema.parse({
    ...getLegalDocumentBodyReference("third-party-notices"),
    status: "approved",
  });
  const releaseBinding = thirdPartyNoticeReleaseBindingSchema.parse({
    applicationId: "ipxease-native-release-test",
    releaseId: "release-test",
    releaseVersion: "1.0.0-test",
    buildVersion: "100",
    artifactSha256: DIGEST_A,
    embeddedNoticeIndexSha256: DIGEST_B,
    runtimeManifestSha256: DIGEST_C,
    correspondingSourceRequired: true,
    correspondingSourceZipSha256: DIGEST_D,
    w05Contract: { version: "w05-v1", digest: DIGEST_E },
    w18Contract: { version: "w18-v1", digest: DIGEST_F },
  });
  const inventory = thirdPartyNoticeInventorySchema.parse({
    ...thirdPartyNoticeInventory,
    id: "third-party-notices-inventory-test",
    status: "approved",
    generatedAt: "2026-08-29T12:00:00+01:00",
    generator: { id: "test-generator", version: "1", sha256: DIGEST_A },
    sourceInputs: thirdPartyNoticeInventory.sourceInputs.map((input) => ({
      ...input,
      status: "verified",
      sha256: input.sha256 ?? DIGEST_A,
    })),
    applications: [
      {
        applicationId: "ipxease-website-release-test",
        displayName: "IPXEase website",
        kind: "website",
        sourceRevision: "4bfa6bf81b9617158e22e76dadc34855d8d2a8e1",
        version: "1.0.0-test",
        buildVersion: "100",
        sealStatus: "sealed",
        releaseId: "website-release-test",
        artifactSha256: DIGEST_E,
        sbomSha256: DIGEST_F,
        embeddedNoticeIndexSha256: null,
        runtimeManifestSha256: null,
        historicalNames: [],
      },
      {
        applicationId: releaseBinding.applicationId,
        displayName: "IPXEase",
        kind: "native",
        sourceRevision: "2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
        version: releaseBinding.releaseVersion,
        buildVersion: releaseBinding.buildVersion,
        sealStatus: "sealed",
        releaseId: releaseBinding.releaseId,
        artifactSha256: releaseBinding.artifactSha256,
        sbomSha256: null,
        embeddedNoticeIndexSha256: releaseBinding.embeddedNoticeIndexSha256,
        runtimeManifestSha256: releaseBinding.runtimeManifestSha256,
        historicalNames: ["PXEase", "PXE Studio"],
      },
    ],
    releaseBinding,
    components: [
      {
        id: "component-test",
        applicationId: releaseBinding.applicationId,
        ecosystem: "other",
        purl: "pkg:generic/test-component@1.0.0",
        packageName: "Test component",
        version: "1.0.0",
        publicationClass: "shipped",
        distributionScopes: ["native-shipped-runtime"],
        licenceExpression: "MIT",
        licenceTextReferences: [
          {
            id: "component-test-licence",
            path: "Resources/App/ThirdParty/Licenses/TEST.txt",
            sha256: DIGEST_A,
          },
        ],
        requiredNoticeReferences: [
          {
            id: "component-test-notice",
            path: "THIRD_PARTY_NOTICES.md",
            sha256: DIGEST_B,
          },
        ],
        copyrightOrNotice: "Test-only notice",
        sourceIdentity: {
          upstreamUrl: "https://example.com/test-component",
          revision: "test-revision",
          tag: "v1.0.0",
          archiveSha256: DIGEST_C,
          sourceTreeSha256: DIGEST_D,
        },
        sourceOffer: {
          disposition: "required-sealed",
          evidenceInputIds: ["native-source-archive-tool"],
        },
        provenance: {
          sourceInputIds: ["native-package-lock"],
          reachability: "shipped",
          reachabilityEvidenceInputIds: ["native-runtime-manifest"],
          inputIdentitySha256: DIGEST_E,
        },
        publicReferences: [
          {
            id: "component-test-public-notice",
            kind: "notice",
            label: "Test component notice",
            href: "/legal/third-party-notices#component-test",
            sha256: DIGEST_B,
            reviewStatus: "reviewed",
          },
          {
            id: "component-test-public-source",
            kind: "source",
            label: "Test component source",
            href: "/legal/third-party-notices#source-component-test",
            sha256: DIGEST_D,
            reviewStatus: "reviewed",
          },
        ],
      },
      {
        id: "qualification-component-test",
        applicationId: releaseBinding.applicationId,
        ecosystem: "other",
        purl: "pkg:generic/qualification-component@1.0.0",
        packageName: "Qualification component",
        version: "1.0.0",
        publicationClass: "non-shipped",
        distributionScopes: ["test-qualification-only"],
        licenceExpression: "MIT",
        licenceTextReferences: [
          {
            id: "qualification-component-licence",
            path: "Resources/Qualification/ThirdParty/Licenses/TEST.txt",
            sha256: DIGEST_A,
          },
        ],
        requiredNoticeReferences: [
          {
            id: "qualification-component-notice",
            path: "Resources/Qualification/ThirdParty/manifest.json",
            sha256: DIGEST_B,
          },
        ],
        copyrightOrNotice: "Test-only qualification notice",
        sourceIdentity: {
          upstreamUrl: "https://example.com/qualification-component",
          revision: "qualification-revision",
          tag: null,
          archiveSha256: DIGEST_C,
          sourceTreeSha256: null,
        },
        sourceOffer: { disposition: "not-required", evidenceInputIds: [] },
        provenance: {
          sourceInputIds: ["native-package-lock"],
          reachability: "test-qualification-only",
          reachabilityEvidenceInputIds: ["native-runtime-manifest-validator"],
          inputIdentitySha256: DIGEST_F,
        },
        publicReferences: [],
      },
    ],
    componentCount: 2,
    review: {
      status: "approved",
      reviewedAt: "2026-08-29T12:00:00+01:00",
      effectiveDate: "2026-08-29",
      nextReviewDate: "2026-09-29",
      qualifiedApprover: {
        name: "Test-only inventory reviewer",
        role: "Software-licensing reviewer",
        qualification: "Test fixture qualification",
        approvedAt: "2026-08-29",
      },
    },
    unresolvedRequirements: [],
  });
  const body = thirdPartyNoticeBodySchema.parse({
    ...thirdPartyNoticeBody,
    status: "approved",
    inventoryId: inventory.id,
    releaseId: releaseBinding.releaseId,
    sections: [
      {
        id: "notices",
        heading: "Notices",
        body: ["Test-only approved notice body."],
      },
    ],
  });
  const expectedBinding = thirdPartyNoticeExpectedBindingSchema.parse({
    releaseBinding,
    inventorySha256: thirdPartyNoticeInventorySourceSha256,
  });

  return {
    legalDocument,
    bodyReference,
    body,
    inventory,
    inventorySourceSha256: thirdPartyNoticeInventorySourceSha256,
    expectedBinding,
  };
}

function reasonFor(input: ThirdPartyNoticePublicationInput): string {
  const result = verifyThirdPartyNoticePublication(input, FREEZE_TIME);
  if (result.status !== "blocked") throw new Error("Expected publication to be blocked");
  return result.reason;
}

describe("Third-party Notices unavailable source", () => {
  it("keeps the canonical route unpublished with release-bound consequence copy", () => {
    expect(selectThirdPartyNoticePublication(FREEZE_TIME)).toEqual({
      status: "blocked",
      routeId: "legal-third-party-notices",
      reason: "legal-not-approved",
      ...thirdPartyNoticeRouteCopy.blocked,
      privacyCrossReference: null,
    });
    expect(getApprovedThirdPartyNoticeBody(FREEZE_TIME)).toBeNull();
    expect(thirdPartyNoticeRouteCopy).toMatchObject({
      eyebrow: "Legal · unpublished draft",
      statusLabel: "Unpublished",
      privacyCrossReference: null,
    });
    expect(thirdPartyNoticeRouteCopy.blocked.body).toContain(
      "Public distribution of a native build remains blocked",
    );
    expect(thirdPartyNoticeRouteCopy.blocked.body).toContain(
      "Privacy, commerce and support-data gates remain separate",
    );
  });

  it("records exact deterministic inputs without claiming a complete inventory", () => {
    expect(thirdPartyNoticeInventory).toMatchObject({
      status: "unavailable",
      generatedAt: null,
      generator: null,
      releaseBinding: null,
      components: [],
      componentCount: 0,
      review: { status: "unreviewed", qualifiedApprover: null },
    });
    expect(thirdPartyNoticeInventory.sourceInputs).toEqual(
      expect.arrayContaining([
        expect.objectContaining({
          id: "website-package-lock",
          sourceRevision: "4bfa6bf81b9617158e22e76dadc34855d8d2a8e1",
          sha256: "0790d4280a5532b01ba58a66608334b5195e61ea710259bd9a98c83c19e564a1",
        }),
        expect.objectContaining({
          id: "native-third-party-notices",
          sourceRevision: "2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
          sha256: "6bc924140da43ccb002d3e4604ebbb4bf53e37634aa04a06ffd54d762b072baf",
        }),
      ]),
    );
    expect(thirdPartyNoticeInventory.applications.at(1)?.historicalNames).toEqual([
      "PXEase",
      "PXE Studio",
    ]);
  });

  it("contains no source-offer location or storage identity", () => {
    const source = readFileSync(
      resolve(process.cwd(), "content/legal/generated/third-party-notices.inventory.json"),
      "utf8",
    );
    expect(source).not.toMatch(/"(?:sourceOfferUrl|bucket|objectKey|objectVersionId)"/);
    expect(source).not.toMatch(/https?:\/\//);
  });

  it("locks the exact body and generated-inventory file digests", () => {
    const bodySource = readFileSync(
      resolve(process.cwd(), "content/legal/third-party-notices.draft.md"),
      "utf8",
    );
    const inventorySource = readFileSync(
      resolve(process.cwd(), "content/legal/generated/third-party-notices.inventory.json"),
      "utf8",
    );

    expect(sha256(bodySource)).toBe(thirdPartyNoticeBody.sourceSha256);
    expect(sha256(inventorySource)).toBe(thirdPartyNoticeInventorySourceSha256);
  });
});

describe("Third-party Notices publication verifier", () => {
  it("accepts only the exact fully bound test fixture", () => {
    const result = verifyThirdPartyNoticePublication(approvedFixture(), FREEZE_TIME);
    expect(result).toMatchObject({
      status: "approved",
      routeId: "legal-third-party-notices",
      publicationIdentity: { releaseId: "release-test" },
      privacyCrossReference: null,
    });
    if (result.status !== "approved") throw new Error("Expected approved publication fixture");
    expect(result.components.map((component) => component.id)).toEqual(["component-test"]);
    expect(
      result.components[0]?.references.every((reference) => reference.href.startsWith("/")),
    ).toBe(true);
    expect(JSON.stringify(result)).not.toContain("https://example.com");
    expect(JSON.stringify(result)).not.toMatch(/bucket|objectKey|objectVersionId/);
    expect(
      thirdPartyNoticePublicReferenceSchema.safeParse({
        id: "external-reference",
        kind: "source",
        label: "External source",
        href: "https://vendor.example/source",
        sha256: DIGEST_A,
        reviewStatus: "reviewed",
      }).success,
    ).toBe(false);
  });

  it("fails closed across legal, body, inventory and source-input gates", () => {
    const fixture = approvedFixture();
    expect(
      reasonFor({
        ...fixture,
        legalDocument: getLegalDocument("third-party-notices"),
      }),
    ).toBe("legal-not-approved");
    expect(reasonFor({ ...fixture, bodyReference: null })).toBe("body-reference-not-approved");
    expect(
      reasonFor({
        ...fixture,
        body: { ...fixture.body, status: "draft" },
      }),
    ).toBe("body-not-approved");
    expect(
      reasonFor({
        ...fixture,
        body: { ...fixture.body, sourceSha256: DIGEST_A },
      }),
    ).toBe("body-identity-mismatch");
    expect(
      reasonFor({
        ...fixture,
        inventory: { ...fixture.inventory, status: "generated" },
      }),
    ).toBe("inventory-unavailable");
    expect(
      reasonFor({
        ...fixture,
        inventorySourceSha256: DIGEST_A,
      }),
    ).toBe("inventory-identity-mismatch");
    expect(
      reasonFor({
        ...fixture,
        inventory: {
          ...fixture.inventory,
          review: { ...fixture.inventory.review, nextReviewDate: "2026-08-30" },
        },
      }),
    ).toBe("inventory-review-not-current");
    expect(
      reasonFor({
        ...fixture,
        inventory: {
          ...fixture.inventory,
          sourceInputs: fixture.inventory.sourceInputs.map((input, index) =>
            index === 0 ? { ...input, status: "missing", sha256: null } : input,
          ),
        },
      }),
    ).toBe("source-input-unverified");
  });

  it("fails closed across sealed release and external digest contracts", () => {
    const fixture = approvedFixture();
    const binding = fixture.inventory.releaseBinding;
    if (!binding || !fixture.expectedBinding) throw new Error("Missing approved binding fixture");
    expect(
      reasonFor({
        ...fixture,
        inventory: {
          ...fixture.inventory,
          applications: fixture.inventory.applications.map((application) => ({
            ...application,
            sealStatus: "unsealed",
          })),
        },
      }),
    ).toBe("application-identity-unsealed");
    expect(
      reasonFor({
        ...fixture,
        inventory: { ...fixture.inventory, releaseBinding: null },
      }),
    ).toBe("release-binding-missing");
    expect(
      reasonFor({
        ...fixture,
        inventory: {
          ...fixture.inventory,
          releaseBinding: { ...binding, embeddedNoticeIndexSha256: DIGEST_A },
        },
      }),
    ).toBe("embedded-notice-index-mismatch");
    expect(
      reasonFor({
        ...fixture,
        inventory: {
          ...fixture.inventory,
          releaseBinding: { ...binding, runtimeManifestSha256: DIGEST_A },
        },
      }),
    ).toBe("runtime-manifest-mismatch");
    expect(
      reasonFor({
        ...fixture,
        inventory: {
          ...fixture.inventory,
          releaseBinding: {
            ...binding,
            correspondingSourceRequired: false,
            correspondingSourceZipSha256: null,
          },
        },
        expectedBinding: {
          ...fixture.expectedBinding,
          releaseBinding: {
            ...fixture.expectedBinding.releaseBinding,
            correspondingSourceRequired: false,
            correspondingSourceZipSha256: null,
          },
        },
      }),
    ).toBe("corresponding-source-mismatch");
    expect(
      reasonFor({
        ...fixture,
        inventory: {
          ...fixture.inventory,
          components: fixture.inventory.components.map((component) => ({
            ...component,
            sourceOffer: { disposition: "not-required", evidenceInputIds: [] },
          })),
        },
      }),
    ).toBe("corresponding-source-mismatch");
    expect(
      reasonFor({
        ...fixture,
        inventory: {
          ...fixture.inventory,
          releaseBinding: { ...binding, correspondingSourceZipSha256: null },
        },
      }),
    ).toBe("corresponding-source-missing");
    expect(
      reasonFor({
        ...fixture,
        expectedBinding: {
          ...fixture.expectedBinding,
          releaseBinding: {
            ...fixture.expectedBinding.releaseBinding,
            w18Contract: {
              ...fixture.expectedBinding.releaseBinding.w18Contract,
              digest: DIGEST_A,
            },
          },
        },
      }),
    ).toBe("digest-contract-mismatch");
  });

  it("rejects an empty or orphaned component set", () => {
    const fixture = approvedFixture();
    expect(
      reasonFor({
        ...fixture,
        inventory: { ...fixture.inventory, components: [], componentCount: 0 },
      }),
    ).toBe("component-record-incomplete");
    expect(
      reasonFor({
        ...fixture,
        inventory: {
          ...fixture.inventory,
          components: fixture.inventory.components.map((component) => ({
            ...component,
            applicationId: "missing-application",
          })),
        },
      }),
    ).toBe("component-record-incomplete");
    expect(
      reasonFor({
        ...fixture,
        inventory: {
          ...fixture.inventory,
          components: fixture.inventory.components.map((component, index) =>
            index === 0
              ? {
                  ...component,
                  publicReferences: component.publicReferences.map((reference) => ({
                    ...reference,
                    reviewStatus: "pending",
                  })),
                }
              : component,
          ),
        },
      }),
    ).toBe("component-record-incomplete");
  });

  it("rejects unresolved approved inventories and duplicate registry IDs", () => {
    const fixture = approvedFixture();
    expect(
      thirdPartyNoticeInventorySchema.safeParse({
        ...fixture.inventory,
        unresolvedRequirements: ["Test-only unresolved gate"],
      }).success,
    ).toBe(false);

    for (const duplicateRegistry of [
      {
        sourceInputs: [fixture.inventory.sourceInputs[0], fixture.inventory.sourceInputs[0]],
      },
      {
        applications: [fixture.inventory.applications[0], fixture.inventory.applications[0]],
      },
      {
        components: [fixture.inventory.components[0], fixture.inventory.components[0]],
        componentCount: 2,
      },
    ]) {
      expect(
        thirdPartyNoticeInventorySchema.safeParse({
          ...fixture.inventory,
          ...duplicateRegistry,
        }).success,
      ).toBe(false);
    }
  });
});
