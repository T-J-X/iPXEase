import { describe, expect, it } from "vitest";

import { prelaunchHomePageModelFixture } from "./__fixtures__/home-page-model";
import {
  getHomePageModelIssues,
  type HomePageModel,
  type HomeProductMedia,
} from "./home-page-model";

describe("Home model boundary diagnostics", () => {
  it("identifies each public action whose destination is not a local route", () => {
    const cases: readonly { expected: string; model: HomePageModel }[] = [
      {
        expected: "Hero secondary action must reference a non-empty local route.",
        model: {
          ...prelaunchHomePageModelFixture,
          hero: {
            ...prelaunchHomePageModelFixture.hero,
            secondaryAction: {
              ...prelaunchHomePageModelFixture.hero.secondaryAction,
              href: "//external.invalid/workflow",
            },
          },
        },
      },
      {
        expected: "Workflow action must reference a non-empty local route.",
        model: {
          ...prelaunchHomePageModelFixture,
          workflow: { ...prelaunchHomePageModelFixture.workflow, workflowHref: "#workflow" },
        },
      },
      {
        expected: "Pricing action must reference a non-empty local route.",
        model: {
          ...prelaunchHomePageModelFixture,
          pricing: { ...prelaunchHomePageModelFixture.pricing, pricingHref: "/pricing details" },
        },
      },
      {
        expected: "Security action must reference a non-empty local route.",
        model: {
          ...prelaunchHomePageModelFixture,
          proof: { ...prelaunchHomePageModelFixture.proof, securityHref: "/" },
        },
      },
    ];

    for (const { expected, model } of cases) {
      expect(getHomePageModelIssues(model)).toContain(expected);
    }
  });

  it("requires an available release action to remain enabled", () => {
    const model: HomePageModel = {
      ...prelaunchHomePageModelFixture,
      release: {
        ...prelaunchHomePageModelFixture.release,
        artifactVerified: true,
        primaryAction: {
          disabled: true,
          intent: "download",
          label: "Download",
        },
        state: "available",
      },
    };

    expect(getHomePageModelIssues(model)).toContain(
      "An available release requires an enabled download action.",
    );
  });

  it("checks every required verified-screenshot provenance field", () => {
    const completePreview = {
      ...prelaunchHomePageModelFixture.preview,
      capturedAt: "2026-08-29T00:00:00Z",
      kind: "verified-screenshot" as const,
      nativeCommit: "0123456789abcdef",
      nativeVersion: "1.0.0",
      sourcePath: "/reviewed/product.png",
    };
    const missingPreviews: readonly HomeProductMedia[] = [
      {
        ...prelaunchHomePageModelFixture.preview,
        capturedAt: completePreview.capturedAt,
        kind: "verified-screenshot",
        nativeVersion: completePreview.nativeVersion,
        sourcePath: completePreview.sourcePath,
      },
      {
        ...prelaunchHomePageModelFixture.preview,
        capturedAt: completePreview.capturedAt,
        kind: "verified-screenshot",
        nativeCommit: completePreview.nativeCommit,
        sourcePath: completePreview.sourcePath,
      },
      {
        ...prelaunchHomePageModelFixture.preview,
        kind: "verified-screenshot",
        nativeCommit: completePreview.nativeCommit,
        nativeVersion: completePreview.nativeVersion,
        sourcePath: completePreview.sourcePath,
      },
    ];

    for (const preview of missingPreviews) {
      expect(getHomePageModelIssues({ ...prelaunchHomePageModelFixture, preview })).toContain(
        "Verified screenshots require a source, native commit, version, and capture date.",
      );
    }
    expect(
      getHomePageModelIssues({ ...prelaunchHomePageModelFixture, preview: completePreview }),
    ).not.toContain(
      "Verified screenshots require a source, native commit, version, and capture date.",
    );
  });

  it("rejects contradictory media status and kind combinations", () => {
    const approvedUnavailable: HomePageModel = {
      ...prelaunchHomePageModelFixture,
      preview: {
        ...prelaunchHomePageModelFixture.preview,
        kind: "unavailable",
        status: "approved",
      },
    };
    const unavailablePreview: HomePageModel = {
      ...prelaunchHomePageModelFixture,
      preview: {
        ...prelaunchHomePageModelFixture.preview,
        kind: "product-preview",
        status: "unavailable",
      },
    };

    expect(getHomePageModelIssues(approvedUnavailable)).toContain(
      "Home media status and presentation kind must agree.",
    );
    expect(getHomePageModelIssues(unavailablePreview)).toContain(
      "Home media status and presentation kind must agree.",
    );
  });

  it("prevents unavailable media from retaining claim references", () => {
    const model: HomePageModel = {
      ...prelaunchHomePageModelFixture,
      preview: {
        ...prelaunchHomePageModelFixture.preview,
        kind: "unavailable",
        status: "unavailable",
      },
    };

    expect(getHomePageModelIssues(model)).toContain(
      "Unavailable media cannot publish media claim references.",
    );
  });

  it("reports duplicate verified and disclosed claim identifiers", () => {
    const model: HomePageModel = {
      ...prelaunchHomePageModelFixture,
      disclosedClaimIds: [
        ...prelaunchHomePageModelFixture.disclosedClaimIds,
        prelaunchHomePageModelFixture.disclosedClaimIds[0] ?? "release-unavailable",
      ],
      verifiedClaimIds: [
        ...prelaunchHomePageModelFixture.verifiedClaimIds,
        prelaunchHomePageModelFixture.verifiedClaimIds[0] ?? "router-authority",
      ],
    };

    expect(getHomePageModelIssues(model)).toEqual(
      expect.arrayContaining([
        expect.stringMatching(/^Verified claim IDs must be unique:/),
        expect.stringMatching(/^Disclosed claim IDs must be unique:/),
      ]),
    );
  });
});
