import {
  productPage as sourceProductPage,
  workflowPage as sourceWorkflowPage,
} from "@/content/pages";
import { describe, expect, expectTypeOf, it } from "vitest";

import { productRouteDocument, workflowRouteDocument } from "../content-seams";
import { inspectProductEvidence, inspectWorkflowEvidence } from "./evidence-contract";

describe("W03 to W09 production content seam", () => {
  it("preserves the assembled document metadata and structured-data policy", () => {
    expectTypeOf(productRouteDocument.metadata).toEqualTypeOf<typeof sourceProductPage.metadata>();
    expectTypeOf(workflowRouteDocument.metadata).toEqualTypeOf<
      typeof sourceWorkflowPage.metadata
    >();

    expect(productRouteDocument.metadata).toBe(sourceProductPage.metadata);
    expect(workflowRouteDocument.metadata).toBe(sourceWorkflowPage.metadata);
    expect(productRouteDocument.structuredData).toBe(sourceProductPage.structuredData.items);
    expect(workflowRouteDocument.structuredData).toBe(sourceWorkflowPage.structuredData.items);
  });

  it("derives every product sequence from the real W03 records", () => {
    const source = sourceProductPage.content;
    const adapted = productRouteDocument.content;

    expect(Object.keys(source)).toEqual([
      "statement",
      "shortAnswer",
      "evidenceRibbon",
      "situations",
      "featureTruth",
      "controlBoundaries",
      "capabilityIndex",
      "requirements",
      "limitationsAndRecovery",
      "faq",
    ]);
    expect(adapted.route).toBe(sourceProductPage.route.path);
    expect(adapted.hero.title).toBe(source.statement.headline);
    expect(adapted.hero.summary).toBe(source.statement.summary);
    expect(adapted.shortAnswer.items.map((item) => item.text)).toEqual(
      source.shortAnswer.copy.map((item) => item.text),
    );
    expect(adapted.evidenceRibbon.map((item) => item.text)).toEqual(
      source.evidenceRibbon.map((item) => item.text),
    );
    expect(
      adapted.situations.map(({ title, situation, productResponse }) => ({
        title,
        situation,
        productResponse,
      })),
    ).toEqual(
      source.situations.map(({ title, situation, productResponse }) => ({
        title,
        situation,
        productResponse,
      })),
    );
    expect({
      ipxease: adapted.boundaries.product.facts.map((fact) => fact.text),
      router: adapted.boundaries.router.facts.map((fact) => fact.text),
      "silent-never": adapted.boundaries.operator.facts.map((fact) => fact.text),
    }).toEqual(
      Object.fromEntries(
        source.controlBoundaries.map((boundary) => [
          boundary.owner,
          boundary.facts.map((fact) => fact.text),
        ]),
      ),
    );
    expect(
      adapted.features.items.map(({ id, label, body, boundary }) => ({
        id,
        label,
        body,
        boundary,
      })),
    ).toEqual(
      source.featureTruth.map(({ id, label, body, boundary }) => ({
        id,
        label,
        body,
        boundary,
      })),
    );
    expect(
      adapted.capabilityIndex.items.map(({ id, title, detail }) => ({
        id,
        title,
        detail,
      })),
    ).toEqual(
      source.capabilityIndex.map((item) => {
        const claim = sourceProductPage.claims.find((candidate) => candidate.id === item.claimId);
        if (!claim) throw new Error(`Missing source claim ${item.claimId}`);
        return {
          id: `product-capability-${item.order}`,
          title: claim.short,
          detail: claim.detail,
        };
      }),
    );
    expect(adapted.requirements.items.map((item) => item.detail)).toEqual(
      source.requirements.facts.map((item) => item.text),
    );
    expect(
      adapted.limitations.map(({ title, detail, nextAction }) => ({
        title,
        detail,
        nextAction: nextAction.label,
      })),
    ).toEqual(
      source.limitationsAndRecovery.map((item) => ({
        title: item.title,
        detail: item.limitation,
        nextAction: item.nextAction,
      })),
    );
    expect(adapted.questions.map(({ question, answer }) => ({ question, answer }))).toEqual(
      source.faq.map(({ question, answer }) => ({ question, answer })),
    );
    const sourceMedia = sourceProductPage.media[0]!;
    expect(adapted.hero.media.id).toBe(
      sourceMedia.status === "approved" ? sourceMedia.media.id : source.statement.mediaId,
    );
    expect(inspectProductEvidence(adapted)).toEqual([]);
    expect(JSON.stringify(adapted)).not.toMatch(/(?:claim|evidence)-[a-z0-9-]+/iu);
  });

  it("maps the real workflow ledger and media without synthetic sections", () => {
    const source = sourceWorkflowPage.content;
    const adapted = workflowRouteDocument.content;

    expect(Object.keys(source)).toEqual(["introduction", "ledger"]);
    expect(adapted.hero.title).toBe(source.introduction.headline);
    expect(adapted.ledger.stages).toHaveLength(source.ledger.length);
    expect(
      adapted.ledger.stages.map((stage) => ({
        id: stage.id,
        name: stage.name,
        summary: stage.summary,
        input: stage.input,
        authority: stage.authority,
        action: stage.action,
        evidence: stage.evidenceEmitted,
        blocked: stage.blockedState,
        degraded: stage.degradedState,
        next: stage.nextAction,
        media: stage.mediaChapterId,
      })),
    ).toEqual(
      source.ledger.map((stage) => ({
        id: stage.id,
        name: stage.title,
        summary: stage.purpose,
        input: stage.input,
        authority: stage.authority,
        action: stage.action,
        evidence: stage.evidence,
        blocked: stage.blockedState,
        degraded: stage.degradedState,
        next: stage.nextAction,
        media: stage.mediaChapterId,
      })),
    );
    expect(adapted.chapters.map((chapter) => chapter.id)).toEqual(
      source.ledger.map((stage) => stage.mediaChapterId),
    );
    expect(
      adapted.chapters.map((chapter) => ({
        title: chapter.media.title,
        caption: chapter.media.caption,
      })),
    ).toEqual(
      sourceWorkflowPage.media.map((presentation) =>
        presentation.status === "approved"
          ? {
              title: presentation.media.title,
              caption: presentation.media.caption,
            }
          : {
              title: presentation.content.label,
              caption: presentation.content.body,
            },
      ),
    );
    expect(adapted).not.toHaveProperty("stateModel");
    expect(adapted).not.toHaveProperty("readiness");
    expect(adapted).not.toHaveProperty("failureRoute");
    expect(inspectWorkflowEvidence(adapted)).toEqual([]);
    // cspell:ignore LTSC
    expect(adapted.qualification.map((claim) => claim.title)).toEqual([
      "Ubuntu 24.04.4 QEMU UEFI route qualified",
      "Windows 11 IoT LTSC protected-SMB QEMU UEFI route qualified",
    ]);
    expect(adapted.clientBoundary.title).toBe("Multi-client and fleet behaviour is not qualified");
    expect(JSON.stringify(adapted)).not.toMatch(/(?:claim|evidence)-[a-z0-9-]+/iu);
  });

  it("uses only release claims resolved by the same assembled page", () => {
    for (const page of [sourceProductPage, sourceWorkflowPage]) {
      const resolvedClaimIds = new Set(page.claims.map((claim) => claim.id));
      expect(page.release.claimIds.every((claimId) => resolvedClaimIds.has(claimId))).toBe(true);
    }

    expect(productRouteDocument.content.releaseAction.evidence).not.toEqual([]);
    expect(workflowRouteDocument.content.releaseAction.evidence).not.toEqual([]);
    expect(productRouteDocument.content.releaseAction).toMatchObject({
      title: sourceProductPage.release.headline,
      summary: sourceProductPage.release.summary,
      statusLabel: sourceProductPage.release.statusLabel,
      primaryAction: {
        label: sourceProductPage.release.cta.label,
        description: sourceProductPage.release.cta.description,
        enabled: sourceProductPage.release.ctaEnabled,
      },
    });
    expect(workflowRouteDocument.content.releaseAction).toMatchObject({
      title: sourceWorkflowPage.release.headline,
      summary: sourceWorkflowPage.release.summary,
      statusLabel: sourceWorkflowPage.release.statusLabel,
      primaryAction: {
        label: sourceWorkflowPage.release.cta.label,
        description: sourceWorkflowPage.release.cta.description,
        enabled: sourceWorkflowPage.release.ctaEnabled,
      },
    });
  });
});
