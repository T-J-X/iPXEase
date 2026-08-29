import { renderToStaticMarkup } from "react-dom/server";

import { describe, expect, it } from "vitest";

import NotFound from "./not-found";

describe("root not-found state", () => {
  it("renders the required copy and recovery links without client script", () => {
    const html = renderToStaticMarkup(<NotFound />);
    expect(html).toContain("No boot route for this address");
    expect(html).toContain("IPXEase");
    expect(html).not.toContain("<script");
    expect(html).toContain('id="main-content"');
    expect(html).toContain('href="/"');
    expect(html).toContain('href="/product"');
    expect(html).toContain('href="/support"');
    expect(html).toContain('href="/account"');
  });
});
