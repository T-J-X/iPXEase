import { describe, expect, it } from "vitest";

// cspell:ignore IPXE PXEASE SwiftUI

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

const FREEZE_TIME = new Date("2026-08-30T13:00:00+01:00");

describe("route truth", () => {
  it("covers every documented and system route exactly once", () => {
    expect(routeRecords.map((route) => route.id)).toEqual([...ROUTE_IDS]);
    expect(new Set(routeRecords.map((route) => route.path)).size).toBe(routeRecords.length);
    expect(
      routeRecords.filter((route) => route.family === "public").map((route) => route.id),
    ).toEqual([...DOCUMENTED_PUBLIC_ROUTE_IDS]);
    expect(
      routeRecords.filter((route) => route.family === "auth").map((route) => route.id),
    ).toEqual([...DOCUMENTED_AUTH_ROUTE_IDS]);
    expect(
      routeRecords.filter((route) => route.family === "account").map((route) => route.id),
    ).toEqual([...DOCUMENTED_ACCOUNT_ROUTE_IDS]);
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
      selectVerifiedClaim("claim-native-macos-app", "home", new Date("2026-10-01T00:00:00+01:00")),
    ).toThrowError(
      expect.objectContaining<Partial<ClaimPublicationError>>({
        code: "claim-expired",
      }),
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
      expect.objectContaining<Partial<ClaimPublicationError>>({
        code: "evidence-missing",
      }),
    );
  });

  it("fails rather than publishing planned or unavailable claims as capabilities", () => {
    expect(() =>
      selectVerifiedClaim("claim-public-download-available", "download", FREEZE_TIME),
    ).toThrowError(
      expect.objectContaining<Partial<ClaimPublicationError>>({
        code: "claim-not-verified",
      }),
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

  it("publishes only the exact retained Ubuntu and Windows qualification identities", () => {
    expect(selectVerifiedClaim("claim-ubuntu-q1-qualified", "home", FREEZE_TIME)).toMatchObject({
      status: "verified",
      nativeVersion: "R0 Q1 retained Ubuntu qualification at native source 2770a7b",
      detail: expect.stringContaining("Ubuntu 24.04.4 Desktop amd64"),
    });
    expect(selectVerifiedClaim("claim-windows-q2-qualified", "home", FREEZE_TIME)).toMatchObject({
      status: "verified",
      nativeVersion: "R0 Q2 retained Windows qualification at native source 2770a7b",
      detail: expect.stringContaining("build 26100.1742, image index 2"),
    });

    const windowsClaim = claimRecords.find((claim) => claim.id === "claim-windows-q2-qualified");
    expect(windowsClaim?.evidenceIds).not.toContain("evidence-native-windows-q2-build91");
    expect(
      evidenceRecords.find((record) => record.id === "evidence-native-q1-q2-completion"),
    ).toMatchObject({
      sourceRevision: "2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
      location: {
        kind: "repository",
        path: "Docs/PXEASE_R0_Q1_Q2_COMPLETION_2026-08-29.md",
      },
    });
  });

  it("separates private universal binary identity from host acceptance and public release", () => {
    expect(
      selectVerifiedClaim("claim-private-universal-host-package", "home", FREEZE_TIME),
    ).toMatchObject({
      status: "verified",
      detail: expect.stringContaining("Binary architecture is not Intel-host acceptance"),
    });
    expect(
      selectClaimDisclosure("claim-exact-macos-release-support", "home", FREEZE_TIME),
    ).toMatchObject({ status: "unavailable", disclosure: "limitation" });
    expect(
      selectClaimDisclosure("claim-signed-notarised-public-release", "home", FREEZE_TIME),
    ).toMatchObject({ status: "unavailable", disclosure: "limitation" });
  });

  it("binds the native control plane, sealed-menu and reuse claims to current source", () => {
    expect(
      selectVerifiedClaim("claim-swift-native-control-plane", "home", FREEZE_TIME),
    ).toMatchObject({
      status: "verified",
      detail: expect.stringContaining("implemented in Swift"),
      evidenceIds: [
        "evidence-native-swift-package-graph",
        "evidence-native-swiftui-app-entrypoint",
        "evidence-native-runner-surface",
      ],
    });
    expect(
      selectVerifiedClaim("claim-multi-entry-active-generation", "product", FREEZE_TIME),
    ).toMatchObject({
      status: "verified",
      detail: expect.stringContaining("several eligible, firmware-bounded"),
    });
    expect(
      selectVerifiedClaim("claim-managed-media-profile-reuse", "workflow", FREEZE_TIME),
    ).toMatchObject({
      status: "verified",
      detail: expect.stringContaining("without rewriting the same installer to removable media"),
    });
    expect(
      selectClaimDisclosure("claim-multi-client-qualified", "home", FREEZE_TIME),
    ).toMatchObject({
      status: "unavailable",
      disclosure: "limitation",
      detail: expect.stringContaining("reject cross-client reuse"),
    });

    for (const evidenceId of [
      "evidence-native-swift-package-graph",
      "evidence-native-swiftui-app-entrypoint",
      "evidence-native-runner-surface",
      "evidence-native-boot-publication",
      "evidence-native-ipxe-menu-renderer",
      "evidence-native-windows-session-binding",
      "evidence-native-concurrent-client-open",
    ]) {
      expect(evidenceRecords.find((record) => record.id === evidenceId)).toMatchObject({
        sourceRevision: "2770a7b9df1a52014277ece2d34e6bfa9f1409ae",
      });
    }
  });

  it("keeps Secure Boot, physical clients, broader Linux and Mac client routes unavailable", () => {
    for (const claimId of [
      "claim-secure-boot-qualified",
      "claim-physical-client-qualified",
      "claim-broader-linux-qualified",
      "claim-macos-pxe-client-qualified",
    ]) {
      const routeId = claimId === "claim-broader-linux-qualified" ? "home" : "product";
      expect(selectClaimDisclosure(claimId, routeId, FREEZE_TIME)).toMatchObject({
        status: "unavailable",
        disclosure: "limitation",
      });
    }
  });
});
