import { describe, expect, it } from "vitest";

import {
  productFixtureDocument,
  workflowFixtureDocument,
} from "../__fixtures__/route-documents";
import {
  inspectProductEvidence,
  inspectWorkflowEvidence,
} from "./evidence-contract";

describe("W09 evidence contracts", () => {
  it("accepts complete test-only route documents", () => {
    expect(inspectProductEvidence(productFixtureDocument.content)).toEqual([]);
    expect(inspectWorkflowEvidence(workflowFixtureDocument.content)).toEqual(
      [],
    );
  });

  it("fails claim-bearing product copy without an evidence record", () => {
    const content = {
      ...productFixtureDocument.content,
      shortAnswer: {
        ...productFixtureDocument.content.shortAnswer,
        evidence: [],
      },
    };

    expect(inspectProductEvidence(content)).toContainEqual({
      path: "shortAnswer",
      message: "claim-bearing content has no evidence reference",
    });
  });

  it("fails an unavailable record in the verified capability index", () => {
    const group = productFixtureDocument.content.capabilityIndex.groups[0]!;
    const capability = group.capabilities[0]!;
    const reference = capability.evidence[0]!;
    const content = {
      ...productFixtureDocument.content,
      capabilityIndex: {
        ...productFixtureDocument.content.capabilityIndex,
        groups: [
          {
            ...group,
            capabilities: [
              {
                ...capability,
                evidence: [
                  { ...reference, disposition: "unavailable" as const },
                ],
              },
            ],
          },
        ],
      },
    };

    expect(inspectProductEvidence(content)).toContainEqual({
      path: "capabilityIndex.groups[0].capabilities[0].evidence[0]",
      message: "expected verified evidence, received unavailable",
    });
  });

  it("fails workflow records that reorder the canonical operating sequence", () => {
    const content = {
      ...workflowFixtureDocument.content,
      ledger: {
        ...workflowFixtureDocument.content.ledger,
        stages: [...workflowFixtureDocument.content.ledger.stages].reverse(),
      },
    };

    expect(inspectWorkflowEvidence(content)).toContainEqual({
      path: "ledger.stages",
      message: "operational stages do not preserve the canonical sequence",
    });
  });
});
