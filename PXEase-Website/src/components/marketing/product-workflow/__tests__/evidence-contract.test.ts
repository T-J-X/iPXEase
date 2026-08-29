import { describe, expect, it } from "vitest";

import type { ProductMedia } from "../content-seams";
import { productRouteDocument, workflowRouteDocument } from "../content-seams";
import { inspectProductEvidence, inspectWorkflowEvidence } from "./evidence-contract";

type ApprovedProductMedia = Extract<ProductMedia, { status: "approved" }>;
type UnavailableProductMedia = Extract<ProductMedia, { status: "unavailable" }>;

function approvedProductMedia(): ApprovedProductMedia {
  const media = productRouteDocument.content.hero.media;
  if (media.status !== "approved") {
    throw new Error("The real W03 product preview must remain approved presentation media");
  }
  return media;
}

function approvedMediaWith(overrides: Partial<ApprovedProductMedia>): ApprovedProductMedia {
  return { ...approvedProductMedia(), ...overrides };
}

function unavailableMediaWith(
  overrides: Partial<UnavailableProductMedia> = {},
): UnavailableProductMedia {
  const source = approvedProductMedia();
  return {
    status: "unavailable",
    id: source.id,
    kind: "unavailable",
    approval: "unavailable",
    title: source.title,
    alt: source.alt,
    caption: source.caption,
    uiGeneration: null,
    sourcePath: null,
    nativeVersion: null,
    reviewedAt: null,
    expiresAt: null,
    chapterId: null,
    evidence: source.evidence,
    ...overrides,
  };
}

function inspectHeroMedia(media: ProductMedia) {
  return inspectProductEvidence({
    ...productRouteDocument.content,
    hero: { ...productRouteDocument.content.hero, media },
  });
}

function inspectHeroMediaOnly(media: ProductMedia) {
  return inspectHeroMedia(media).filter((issue) => issue.path === "hero.media");
}

describe("W09 evidence contracts", () => {
  it("accepts the assembled W03 product and workflow documents", () => {
    expect(inspectProductEvidence(productRouteDocument.content)).toEqual([]);
    expect(inspectWorkflowEvidence(workflowRouteDocument.content)).toEqual([]);
  });

  it("fails claim-bearing product copy without an evidence record", () => {
    const firstItem = productRouteDocument.content.shortAnswer.items[0]!;
    const content = {
      ...productRouteDocument.content,
      shortAnswer: {
        ...productRouteDocument.content.shortAnswer,
        items: [
          { ...firstItem, evidence: [] },
          ...productRouteDocument.content.shortAnswer.items.slice(1),
        ],
      },
    };

    expect(inspectProductEvidence(content)).toContainEqual({
      path: "shortAnswer.items[0]",
      message: "claim-bearing content has no evidence reference",
    });
  });

  it("fails an unavailable record in the verified capability index", () => {
    const capability = productRouteDocument.content.capabilityIndex.items[0]!;
    const reference = capability.evidence[0]!;
    const content = {
      ...productRouteDocument.content,
      capabilityIndex: {
        ...productRouteDocument.content.capabilityIndex,
        items: [
          {
            ...capability,
            evidence: [{ ...reference, disposition: "unavailable" as const }],
          },
          ...productRouteDocument.content.capabilityIndex.items.slice(1),
        ],
      },
    };

    expect(inspectProductEvidence(content)).toContainEqual({
      path: "capabilityIndex.items[0].evidence[0]",
      message: "expected verified evidence, received unavailable",
    });
  });

  it("fails workflow records that reorder the canonical operating sequence", () => {
    const content = {
      ...workflowRouteDocument.content,
      ledger: {
        ...workflowRouteDocument.content.ledger,
        stages: workflowRouteDocument.content.ledger.stages.toReversed(),
      },
    };

    expect(inspectWorkflowEvidence(content)).toContainEqual({
      path: "ledger.stages",
      message: "operational stages do not preserve the canonical sequence",
    });
  });

  it("reports every empty field in a real evidence record", () => {
    const reference = productRouteDocument.content.hero.evidence[0]!;
    const content = {
      ...productRouteDocument.content,
      hero: {
        ...productRouteDocument.content.hero,
        evidence: [
          {
            ...reference,
            claimId: " ",
            evidenceId: " ",
            label: " ",
            source: " ",
          },
        ],
      },
    };

    expect(inspectProductEvidence(content)).toEqual(
      expect.arrayContaining([
        { path: "hero.evidence[0]", message: "claim ID is empty" },
        { path: "hero.evidence[0]", message: "evidence ID is empty" },
        { path: "hero.evidence[0]", message: "evidence label is empty" },
        { path: "hero.evidence[0]", message: "evidence source is empty" },
      ]),
    );
  });

  it("rejects misleading preview and screenshot media states", () => {
    const unlabelledPreview = approvedMediaWith({
      approval: "screenshot-and-caption",
    });
    const incompleteScreenshot = approvedMediaWith({
      kind: "verified-screenshot",
      sourcePath: null,
      nativeVersion: null,
    });

    expect(inspectHeroMedia(unlabelledPreview)).toContainEqual({
      path: "hero.media",
      message: "product preview is not labelled as a concept",
    });
    expect(inspectHeroMedia(incompleteScreenshot)).toContainEqual({
      path: "hero.media",
      message: "verified screenshot lacks source or native version",
    });
  });

  it("accepts complete screenshots and rejects empty unavailable fallback copy", () => {
    const completeScreenshot = approvedMediaWith({
      kind: "verified-screenshot",
      sourcePath: "/media/verified.png",
      nativeVersion: "IPXEase native 1.0",
    });
    const validUnavailable = unavailableMediaWith();
    const emptyUnavailable = unavailableMediaWith({
      title: " ",
      caption: " ",
    });

    expect(inspectHeroMediaOnly(completeScreenshot)).toEqual([]);
    expect(inspectHeroMediaOnly(validUnavailable)).toEqual([]);
    expect(inspectHeroMediaOnly(emptyUnavailable)).toContainEqual({
      path: "hero.media",
      message: "media fallback copy is empty",
    });
  });
});
