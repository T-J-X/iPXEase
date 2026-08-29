import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, it } from "vitest";

import { productRouteDocument, workflowRouteDocument } from "../content-seams";
import { StructuredData } from "../structured-data";

describe("W09 structured data", () => {
  it("escapes markup-significant characters inside JSON-LD", () => {
    const markup = renderToStaticMarkup(
      <StructuredData
        values={[
          {
            "@context": "https://schema.org",
            name: "</script><script>alert('&')</script>",
          },
        ]}
      />,
    );

    expect(markup).not.toContain("</script><script>");
    expect(markup).toContain("\\u003c/script\\u003e");
    expect(markup).toContain("\\u0026");
  });

  it("publishes nothing while the real W03 route policies remain disabled", () => {
    expect(productRouteDocument.structuredData).toEqual([]);
    expect(workflowRouteDocument.structuredData).toEqual([]);
    expect(
      renderToStaticMarkup(<StructuredData values={productRouteDocument.structuredData} />),
    ).toBe("");
    expect(
      renderToStaticMarkup(<StructuredData values={workflowRouteDocument.structuredData} />),
    ).toBe("");
  });

  it("deduplicates records and serializes an undefined value as JSON null", () => {
    const record = { "@context": "https://schema.org", "@type": "Thing" };
    const markup = renderToStaticMarkup(
      <StructuredData values={[record, record, undefined, undefined]} />,
    );

    expect(markup.match(/type="application\/ld\+json"/gu)).toHaveLength(2);
    expect(markup.match(/\{"@context"/gu)).toHaveLength(1);
    expect(markup).toContain(">null</script>");
  });
});
