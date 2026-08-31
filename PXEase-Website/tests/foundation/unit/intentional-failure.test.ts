import { expect, test } from "vitest";

test.skipIf(process.env.IPXEASE_RUN_FAILURE_PROOFS !== "1")(
  "@intentional-failure Vitest propagates a product failure",
  () => {
    expect("product-failure").toBe("green");
  },
);
