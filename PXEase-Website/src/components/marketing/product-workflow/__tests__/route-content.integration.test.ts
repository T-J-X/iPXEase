import { describe, expect, it } from "vitest";

import { productRouteDocument, workflowRouteDocument } from "../content-seams";
import {
  inspectProductEvidence,
  inspectWorkflowEvidence,
} from "./evidence-contract";

describe("W03 to W09 route-content seam", () => {
  it("provides a current, evidence-complete product route document", () => {
    expect(productRouteDocument.content.route).toBe("/product");
    expect(inspectProductEvidence(productRouteDocument.content)).toEqual([]);
  });

  it("provides a current, evidence-complete workflow route document", () => {
    expect(workflowRouteDocument.content.route).toBe("/workflow");
    expect(inspectWorkflowEvidence(workflowRouteDocument.content)).toEqual([]);
  });
});
