import { describe, expect, it } from "vitest";

import {
  claimRecords,
  evidenceRecords,
  getVerifiedClaimsForRoute,
  selectClaimDisclosure,
  selectVerifiedClaim,
  selectVerifiedClaimFromLedger,
  type ClaimPublicationError,
} from "../claims";
import {
  DOCUMENTED_ACCOUNT_ROUTE_IDS,
  DOCUMENTED_AUTH_ROUTE_IDS,
  DOCUMENTED_PUBLIC_ROUTE_IDS,
  ROUTE_IDS,
} from "../route-ids";
import { getRouteByPath, routeRecords } from "../routes";

const FREEZE_TIME = new Date("2026-08-29T12:00:00+01:00");

describe("route truth", () => {
  it("covers every documented and system route exactly once", () => {
    expect(routeRecords.map((route) => route.id)).toEqual([...ROUTE_IDS]);
    expect(new Set(routeRecords.map((route) => route.path)).size).toBe(routeRecords.length);
    expect(routeRecords.filter((route) => route.family === "public").map((route) => route.id)).toEqual(
      [...DOCUMENTED_PUBLIC_ROUTE_IDS],
    );
    expect(routeRecords.filter((route) => route.family === "auth").map((route) => route.id)).toEqual(
      [...DOCUMENTED_AUTH_ROUTE_IDS],
    );
    expect(routeRecords.filter((route) => route.family === "account").map((route) => route.id)).toEqual(
      [...DOCUMENTED_ACCOUNT_ROUTE_IDS],
    );
  });

  it("resolves static and parameterised public paths", () => {
    expect(getRouteByPath("/").id).toBe("home");
    expect(getRouteByPath("/release-notes/0.1.0").id).toBe("release-note");
    expect(() => getRouteByPath("/missing-route")).toThrow("Unknown content route path");
  });
});

describe("claim publication", () => {
  it("returns only current verified claims for a route path", () => {
    const claims = getVerifiedClaimsForRoute("/", FREEZE_TIME);
    expect(claims.length).toBeGreaterThan(0);
    expect(claims.every((claim) => claim.status === "verified")).toBe(true);
    expect(claims.every((claim) => claim.evidencePaths.length > 0)).toBe(true);
  });

  it("fails when a claim has expired", () => {
    expect(() =>
      selectVerifiedClaim(
        "claim-native-macos-app",
        "home",
        new Date("2026-10-01T00:00:00+01:00"),
      ),
    ).toThrowError(
      expect.objectContaining<Partial<ClaimPublicationError>>({ code: "claim-expired" }),
    );
  });

  it("fails when selected evidence is missing", () => {
    const sourceClaim = claimRecords.find((claim) => claim.id === "claim-native-macos-app");
    if (!sourceClaim) throw new Error("Missing source claim fixture");
    const brokenClaim = {
      ...sourceClaim,
      evidenceIds: ["evidence-deliberately-missing"],
    };
    expect(() =>
      selectVerifiedClaimFromLedger(
        { claims: [brokenClaim], evidence: evidenceRecords },
        brokenClaim.id,
        "home",
        FREEZE_TIME,
      ),
    ).toThrowError(
      expect.objectContaining<Partial<ClaimPublicationError>>({ code: "evidence-missing" }),
    );
  });

  it("fails rather than publishing planned or unavailable claims as capabilities", () => {
    expect(() =>
      selectVerifiedClaim("claim-public-download-available", "download", FREEZE_TIME),
    ).toThrowError(
      expect.objectContaining<Partial<ClaimPublicationError>>({ code: "claim-not-verified" }),
    );
  });

  it("permits the reviewed signing and renamed-artifact limitations on Home", () => {
    expect(
      selectClaimDisclosure("claim-signed-notarised-public-release", "home", FREEZE_TIME),
    ).toMatchObject({ disclosure: "limitation", status: "unavailable" });
    expect(
      selectClaimDisclosure("claim-release-brand-identity", "home", FREEZE_TIME),
    ).toMatchObject({ disclosure: "limitation", status: "unavailable" });
  });
});
