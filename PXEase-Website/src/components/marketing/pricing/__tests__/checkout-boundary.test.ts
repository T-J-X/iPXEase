import { readFileSync } from "node:fs";
import { resolve } from "node:path";

import { describe, expect, it } from "vitest";

describe("checkout browser boundary", () => {
  it("submits only stable public selection keys", () => {
    const source = readFileSync(
      resolve(process.cwd(), "src/components/marketing/pricing/CheckoutAction.tsx"),
      "utf8",
    );

    expect(source.match(/name="[^"]+"/g)).toEqual(['name="offer"', 'name="billingTerm"']);
    expect(source).not.toMatch(
      /name="(?:amount|currency|customer|owner|organisation|priceId|productId)"/i,
    );
  });
});
