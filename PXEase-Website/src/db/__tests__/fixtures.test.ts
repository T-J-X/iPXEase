// cspell:words cardnumber licencekey licensekey paymentinstrument

import { describe, expect, it } from "vitest";
import {
  SYNTHETIC_DUPLICATE_AND_OUT_OF_ORDER_EVENTS,
  SYNTHETIC_FIXTURE_SET,
} from "../fixtures/synthetic";

function allKeys(value: unknown): string[] {
  if (Array.isArray(value)) return value.flatMap(allKeys);
  if (typeof value !== "object" || value === null) return [];
  return Object.entries(value).flatMap(([key, nested]) => [key, ...allKeys(nested)]);
}

describe("synthetic fixtures", () => {
  it("are explicitly classified and contain multiple owners", () => {
    expect(SYNTHETIC_FIXTURE_SET.classification).toBe("synthetic-only");
    expect(SYNTHETIC_FIXTURE_SET.users).toHaveLength(3);
    expect(SYNTHETIC_FIXTURE_SET.organizations).toHaveLength(2);
  });

  it("exercise duplicate and out-of-order delivery", () => {
    const deliveries = SYNTHETIC_DUPLICATE_AND_OUT_OF_ORDER_EVENTS.paddle;
    expect(deliveries[0]?.providerEventId).toBe(deliveries[2]?.providerEventId);
    expect(Date.parse(deliveries[0].occurredAt)).toBeGreaterThan(
      Date.parse(deliveries[1].occurredAt),
    );
  });

  it("contains no application columns for recoverable keys or payment data", () => {
    const keys = allKeys(SYNTHETIC_FIXTURE_SET).map((key) => key.toLowerCase());
    expect(keys).not.toContain("licensekey");
    expect(keys).not.toContain("licencekey");
    expect(keys).not.toContain("cardnumber");
    expect(keys).not.toContain("paymentinstrument");
  });

  it("covers every claimed release architecture at minimum macOS", () => {
    const release = SYNTHETIC_FIXTURE_SET.releases[0];
    const architectures = SYNTHETIC_FIXTURE_SET.releaseArtifactArchitectures.map(
      (row) => row.architecture,
    );
    const cleanEvidence = SYNTHETIC_FIXTURE_SET.releaseEvidence.filter(
      (row) => row.kind === "clean_machine_install_launch_passed",
    );
    expect(release).toBeDefined();
    for (const architecture of architectures) {
      expect(cleanEvidence).toEqual(
        expect.arrayContaining([
          expect.objectContaining({
            targetArchitecture: architecture,
            targetOsVersion: release?.minimumMacos,
            passed: true,
          }),
        ]),
      );
    }
  });
});
