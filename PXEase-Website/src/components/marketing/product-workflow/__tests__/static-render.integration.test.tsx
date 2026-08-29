import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, it } from "vitest";

import {
  productFixtureDocument,
  workflowFixtureDocument,
} from "../__fixtures__/route-documents";
import { ProductExperience } from "../product-experience";
import { WorkflowExperience } from "../workflow-experience";

describe("W09 static route rendering", () => {
  it("renders the complete product sequence without client-side triggers", () => {
    const markup = renderToStaticMarkup(
      <ProductExperience content={productFixtureDocument.content} />,
    );

    expect(markup).toContain('data-route="/product"');
    expect(markup).toContain('id="fixture-short-answer"');
    expect(markup).toContain('id="fixture-boundaries"');
    expect(markup).toContain('id="fixture-capabilities"');
    expect(markup).toContain('id="fixture-requirements"');
    expect(markup).toContain('id="fixture-limitations"');
    expect(markup).toContain('id="fixture-questions"');
    expect(markup).toContain("Product preview");
    expect(markup).toContain("FIXTURE-EVIDENCE-capability");
    expect(markup).not.toMatch(/\shidden(?:=|\s|>)/u);
    expect(markup).not.toMatch(/<(?:dd|p)>\s*<\/(?:dd|p)>/u);
  });

  it("renders all five workflow stages and their evidence chapters", () => {
    const markup = renderToStaticMarkup(
      <WorkflowExperience content={workflowFixtureDocument.content} />,
    );
    const stagePositions = [
      'id="discover"',
      'id="prepare"',
      'id="publish"',
      'id="observe"',
      'id="diagnose-recover"',
    ].map((token) => markup.indexOf(token));

    expect(markup).toContain('data-route="/workflow"');
    expect(stagePositions.every((position) => position >= 0)).toBe(true);
    expect(stagePositions).toEqual([...stagePositions].sort((a, b) => a - b));
    expect(markup).toContain('id="fixture-chapter-diagnose-recover"');
    expect(markup).toContain("Fixture evidence output");
    expect(markup).toContain("<details");
    expect(markup).not.toMatch(/\shidden(?:=|\s|>)/u);
    expect(markup).not.toMatch(/<(?:dd|p)>\s*<\/(?:dd|p)>/u);
  });
});
