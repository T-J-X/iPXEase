import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, it } from "vitest";

import { productRouteDocument, workflowRouteDocument } from "../content-seams";
import { ProductExperience } from "../product-experience";
import { RouteLoading } from "../route-loading";
import { WorkflowExperience } from "../workflow-experience";

describe("W09 production static route rendering", () => {
  it("renders the source-backed product sequence without client triggers", () => {
    const markup = renderToStaticMarkup(
      <ProductExperience content={productRouteDocument.content} />,
    );

    expect(markup).toContain('data-route="/product"');
    expect(markup).toContain('<main id="main-content"');
    expect(markup).toContain('tabindex="-1"');
    expect(markup).toContain('id="product-short-answer"');
    expect(markup).toContain('id="product-control-boundaries"');
    expect(markup).toContain('id="product-capability-index"');
    expect(markup).toContain('id="product-requirements"');
    expect(markup).toContain(productRouteDocument.content.hero.media.caption);
    expect(markup).toContain(productRouteDocument.content.capabilityIndex.items[0]!.id);
    expect(markup).toContain('aria-disabled="true"');
    expect(markup).not.toContain("fixture-");
    expect(markup).not.toMatch(/\shidden(?:=|\s|>)/u);
    expect(markup).not.toMatch(/<(?:dd|p)>\s*<\/(?:dd|p)>/u);
  });

  it("renders all source-backed workflow stages and media chapters", () => {
    const markup = renderToStaticMarkup(
      <WorkflowExperience content={workflowRouteDocument.content} />,
    );
    const stagePositions = workflowRouteDocument.content.ledger.stages.map((stage) =>
      markup.indexOf(`id="${stage.id}"`),
    );

    expect(markup).toContain('data-route="/workflow"');
    expect(markup).toContain('<main id="main-content"');
    expect(markup).toContain('tabindex="-1"');
    expect(stagePositions.every((position) => position >= 0)).toBe(true);
    expect(stagePositions).toEqual(stagePositions.toSorted((a, b) => a - b));
    for (const chapter of workflowRouteDocument.content.chapters) {
      expect(markup).toContain(`id="${chapter.id}"`);
      expect(markup).toContain(chapter.media.caption);
    }
    expect(markup).toContain(workflowRouteDocument.content.ledger.stages[0]!.evidenceEmitted);
    expect(markup).toContain("<details");
    expect(markup).not.toContain("fixture-");
    expect(markup).not.toMatch(/\shidden(?:=|\s|>)/u);
    expect(markup).not.toMatch(/<(?:dd|p)>\s*<\/(?:dd|p)>/u);
  });

  it("keeps complete source-backed content in each streaming fallback", () => {
    const productMarkup = renderToStaticMarkup(
      <RouteLoading routeLabel="product">
        <ProductExperience content={productRouteDocument.content} />
      </RouteLoading>,
    );
    const workflowMarkup = renderToStaticMarkup(
      <RouteLoading routeLabel="workflow">
        <WorkflowExperience content={workflowRouteDocument.content} />
      </RouteLoading>,
    );

    expect(productMarkup).toContain("<output");
    expect(productMarkup).toContain('data-route="/product"');
    expect(productMarkup).toContain('id="product-control-boundaries"');
    expect(workflowMarkup).toContain("<output");
    expect(workflowMarkup).toContain('data-route="/workflow"');
    expect(workflowMarkup).toContain('id="diagnose-recover"');
  });
});
