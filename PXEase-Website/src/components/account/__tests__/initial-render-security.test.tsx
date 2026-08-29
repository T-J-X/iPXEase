import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, it } from "vitest";

import { activeLicence } from "../__fixtures__/account-fixtures";
import { AccountLicence } from "../licence-view";
import type { AccountFormAction } from "../types";

const noOpAction: AccountFormAction = async () => ({
  state: "success",
  requestId: "synthetic-request-reference",
  data: { completed: true, refresh: "none" },
});

describe("initial licence rendering", () => {
  it("contains only the producer-masked value before a gated reveal", () => {
    const html = renderToStaticMarkup(
      <AccountLicence
        licence={activeLicence}
        rotateRequestKey="synthetic-rotation-request"
        rotateLicenceAction={noOpAction}
      />,
    );

    expect(html).toContain("MASK-••••-TAIL");
    expect(html).not.toContain("UNMASKED-SENTINEL");
  });

  it("fails closed when the initial projection accidentally supplies an unmasked value", () => {
    const html = renderToStaticMarkup(
      <AccountLicence
        licence={{ ...activeLicence, maskedKey: "UNMASKED-SENTINEL" }}
        rotateRequestKey="synthetic-rotation-request"
        rotateLicenceAction={noOpAction}
      />,
    );

    expect(html).toContain("Key unavailable");
    expect(html).not.toContain("UNMASKED-SENTINEL");
    expect(html).not.toContain("Reveal full key");
  });
});
