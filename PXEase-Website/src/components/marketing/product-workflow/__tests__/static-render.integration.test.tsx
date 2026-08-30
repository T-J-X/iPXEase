import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, it } from "vitest";

import { productRouteDocument, workflowRouteDocument } from "../content-seams";
import { ProductExperience } from "../product-experience";
import { WorkflowExperience } from "../workflow-experience";

const rawProducerIdPattern = /(?:claim|evidence)-[a-z0-9-]+/iu;

describe("W09 production static route rendering", () => {
  it("renders one concise product story with the W02 authority map and complete disclosures", () => {
    const markup = renderToStaticMarkup(
      <ProductExperience content={productRouteDocument.content} />,
    );

    expect(markup).toContain('data-route="/product"');
    expect(markup).toContain('<main id="main-content"');
    expect(markup).toContain('tabindex="-1"');
    expect(markup).toContain('data-selected-route="windows"');
    expect(markup).toContain("One selected illustration · not a concurrent-client claim.");
    expect(markup).toContain('id="product-short-answer"');
    expect(markup).toContain('id="product-control-boundaries"');
    expect(markup).toContain('id="product-capability-index"');
    expect(markup).toContain('id="product-requirements"');
    expect(markup).toContain(productRouteDocument.content.hero.media.caption);
    expect(markup).toContain(productRouteDocument.content.hero.title);
    expect(markup).toContain(productRouteDocument.content.limitations.at(-1)!.detail);
    expect(markup).toContain(productRouteDocument.content.questions.at(-1)!.answer);
    expect(markup).toContain('aria-disabled="true"');
    expect(markup).not.toContain("fixture-");
    expect(markup).not.toContain("data-claim-id");
    expect(markup).not.toContain("data-evidence-id");
    expect(markup).not.toMatch(rawProducerIdPattern);
    expect(markup).not.toMatch(/<(?:dd|p)>\s*<\/(?:dd|p)>/u);
  });

  it("renders one five-stage workflow, one outcome object and one terminal band", () => {
    const markup = renderToStaticMarkup(
      <WorkflowExperience content={workflowRouteDocument.content} />,
    );

    expect(markup).toContain('data-route="/workflow"');
    expect(markup).toContain('<main id="main-content"');
    expect(markup).toContain('tabindex="-1"');
    for (const stage of workflowRouteDocument.content.ledger.stages) {
      expect(markup.match(new RegExp(`id="${stage.id}"`, "gu"))).toHaveLength(1);
      expect(
        markup.match(new RegExp(stage.summary.replace(/[.*+?^${}()|[\]\\]/gu, "\\$&"), "gu")),
      ).toHaveLength(1);
    }
    expect(markup).toContain('id="workflow-outcome-title"');
    expect(markup).toContain('aria-label="Stop and reconcile"');
    expect(markup).not.toContain('id="chapter-');
    expect(markup).not.toContain("data-claim-id");
    expect(markup).not.toContain("data-evidence-id");
    expect(markup).not.toMatch(rawProducerIdPattern);
    expect(markup).not.toContain("fixture-");
    expect(markup).not.toMatch(/<(?:dd|p)>\s*<\/(?:dd|p)>/u);
  });
});
