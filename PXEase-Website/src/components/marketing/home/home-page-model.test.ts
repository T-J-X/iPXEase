import { describe, expect, it } from "vitest";

import { prelaunchHomePageModelFixture } from "./__fixtures__/home-page-model";
import type { HomeActionIntent, HomeReleaseState } from "./home-page-model";
import { getHomePageModelIssues } from "./home-page-model";

describe("home-page model safety", () => {
  it("accepts the bounded prelaunch presentation", () => {
    expect(getHomePageModelIssues(prelaunchHomePageModelFixture)).toEqual([]);
  });

  it("rejects a download action before the release is available", () => {
    const model = {
      ...prelaunchHomePageModelFixture,
      release: {
        ...prelaunchHomePageModelFixture.release,
        primaryAction: {
          disabled: false,
          href: "/download",
          intent: "download" as const,
          label: "Download",
        },
      },
    };

    expect(getHomePageModelIssues(model)).toEqual(
      expect.arrayContaining([
        "Release state prelaunch requires the trial-list action.",
        "A download action cannot render before a verified release is available.",
      ]),
    );
  });

  it("requires artifact evidence for an available release", () => {
    const model = {
      ...prelaunchHomePageModelFixture,
      release: {
        ...prelaunchHomePageModelFixture.release,
        primaryAction: {
          disabled: false,
          href: "/download",
          intent: "download" as const,
          label: "Download",
        },
        state: "available" as const,
      },
    };

    expect(getHomePageModelIssues(model)).toContain(
      "An available release requires verified artifact evidence.",
    );
  });

  it.each([
    ["prelaunch", "trial-list", false, "/release-updates"],
    ["private_beta", "request-access", false, "/request-access"],
    ["public_trial", "start-trial", false, "/trial"],
    ["available", "download", true, "/download"],
    ["paused", "release-updates", false, "/release-updates"],
    ["recalled", "security-notice", false, "/security"],
  ] as const)(
    "accepts the bounded %s release action",
    (
      state: HomeReleaseState,
      intent: HomeActionIntent,
      artifactVerified: boolean,
      href: string,
    ) => {
      const model = {
        ...prelaunchHomePageModelFixture,
        release: {
          ...prelaunchHomePageModelFixture.release,
          artifactVerified,
          primaryAction: {
            disabled: false,
            href,
            intent,
            label: "Synthetic action",
          },
          state,
        },
      };

      expect(getHomePageModelIssues(model)).toEqual([]);
    },
  );

  it("rejects an empty or external primary route", () => {
    const emptyRouteModel = {
      ...prelaunchHomePageModelFixture,
      release: {
        ...prelaunchHomePageModelFixture.release,
        primaryAction: {
          ...prelaunchHomePageModelFixture.release.primaryAction,
          href: "#",
        },
      },
    };
    const externalRouteModel = {
      ...prelaunchHomePageModelFixture,
      release: {
        ...prelaunchHomePageModelFixture.release,
        primaryAction: {
          ...prelaunchHomePageModelFixture.release.primaryAction,
          href: "https://example.invalid/download",
        },
      },
    };

    expect(getHomePageModelIssues(emptyRouteModel)).toContain(
      "Primary release action must reference a non-empty local route.",
    );
    expect(getHomePageModelIssues(externalRouteModel)).toContain(
      "Primary release action must reference a non-empty local route.",
    );
  });

  it("accepts a disabled prelaunch action without a destination", () => {
    const model = {
      ...prelaunchHomePageModelFixture,
      release: {
        ...prelaunchHomePageModelFixture.release,
        primaryAction: {
          disabled: true,
          intent: "trial-list" as const,
          label: "Join the trial list",
        },
      },
    };

    expect(getHomePageModelIssues(model)).toEqual([]);
  });

  it("rejects a destination on a disabled action", () => {
    const model = {
      ...prelaunchHomePageModelFixture,
      release: {
        ...prelaunchHomePageModelFixture.release,
        primaryAction: {
          disabled: true,
          href: "/release-updates",
          intent: "trial-list" as const,
          label: "Join the trial list",
        },
      },
    };

    expect(getHomePageModelIssues(model)).toContain(
      "A disabled primary release action must not carry a destination.",
    );
  });

  it("requires the exact conceptual-media label", () => {
    const model = {
      ...prelaunchHomePageModelFixture,
      preview: {
        ...prelaunchHomePageModelFixture.preview,
        label: "App screen",
      },
    };

    expect(getHomePageModelIssues(model)).toContain(
      "Conceptual media must carry the exact visible label “Product preview”.",
    );
  });

  it("requires provenance for a verified screenshot", () => {
    const model = {
      ...prelaunchHomePageModelFixture,
      preview: {
        ...prelaunchHomePageModelFixture.preview,
        kind: "verified-screenshot" as const,
      },
    };

    expect(getHomePageModelIssues(model)).toContain(
      "Verified screenshots require a source, native commit, version, and capture date.",
    );
  });

  it("rejects a referenced claim that is not verified for the route", () => {
    const model = {
      ...prelaunchHomePageModelFixture,
      verifiedClaimIds: prelaunchHomePageModelFixture.verifiedClaimIds.filter(
        (claimId) => claimId !== "router-authority",
      ),
    };

    expect(getHomePageModelIssues(model)).toContain(
      "Capability claim router-authority is not verified for the home route.",
    );
  });

  it("rejects duplicate content identifiers", () => {
    const duplicateOffer = prelaunchHomePageModelFixture.pricing.offers.at(0);
    if (!duplicateOffer) {
      throw new Error("The synthetic fixture must include one pricing offer.");
    }

    const model = {
      ...prelaunchHomePageModelFixture,
      pricing: {
        ...prelaunchHomePageModelFixture.pricing,
        offers: [
          ...prelaunchHomePageModelFixture.pricing.offers,
          duplicateOffer,
        ],
      },
    };

    expect(getHomePageModelIssues(model)).toContain(
      "pricing offers require unique IDs: synthetic-trial.",
    );
  });
});
