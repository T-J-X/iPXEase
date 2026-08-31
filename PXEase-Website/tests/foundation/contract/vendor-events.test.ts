import { describe, expect, it } from "vitest";

import { buildAdversarialDeliveries, orderedVendorEvents } from "../fixtures/vendor-events";

describe("vendor event delivery fixture", () => {
  it("creates delayed, shuffled, and duplicate deliveries deterministically", () => {
    const options = {
      seed: 17,
      duplicateEventIds: ["evt-synthetic-paddle-0001"],
      delayStepMilliseconds: 50,
    } as const;

    const first = buildAdversarialDeliveries(orderedVendorEvents, options);
    const second = buildAdversarialDeliveries(orderedVendorEvents, options);

    expect(first).toEqual(second);
    expect(first).toHaveLength(orderedVendorEvents.length + 1);
    expect(first.filter((delivery) => delivery.duplicateOf)).toHaveLength(1);
    expect(first.map((delivery) => delivery.delayMilliseconds)).not.toEqual(
      first.map((delivery) => delivery.delayMilliseconds).toReversed(),
    );
  });

  it("contains sandbox-only identifiers and no raw licence material", () => {
    expect(orderedVendorEvents.every((event) => event.environment === "sandbox")).toBe(true);
    expect(JSON.stringify(orderedVendorEvents)).not.toMatch(/license[-_ ]?key/i);
  });
});
