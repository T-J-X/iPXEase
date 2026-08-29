import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

import { describe, expect, it } from "vitest";

describe("checkout browser boundary", () => {
  it("submits only stable public selection keys", () => {
    const source = readFileSync(
      fileURLToPath(new URL("../CheckoutAction.tsx", import.meta.url)),
      "utf8",
    );

    expect(source.match(/name="[^"]+"/g)).toEqual([
      'name="offer"',
      'name="billingTerm"',
    ]);
    expect(source).not.toMatch(
      /name="(?:amount|currency|customer|owner|organisation|priceId|productId)"/i,
    );
  });
});
