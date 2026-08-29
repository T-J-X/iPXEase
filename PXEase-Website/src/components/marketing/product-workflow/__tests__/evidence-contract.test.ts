import { describe, expect, it } from "vitest";

import { productRouteDocument, workflowRouteDocument } from "../content-seams";
import { inspectProductEvidence, inspectWorkflowEvidence } from "./evidence-contract";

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
});
