import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, it } from "vitest";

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
});
