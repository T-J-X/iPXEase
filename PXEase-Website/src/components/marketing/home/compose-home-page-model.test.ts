import { describe, expect, it } from "vitest";

import { getVerifiedClaimsForRoute, selectClaimDisclosuresForRoute } from "@/content/claims";
import { homePageContent, homeProofSequence } from "@/content/home";
import { getMediaPresentationForRoute } from "@/content/media";
import { getPricingOffers } from "@/content/pricing";
import { productShortAnswer, productSituations } from "@/content/product";
import { getCurrentReleasePresentation } from "@/content/releases";
import { getRoute, resolveRoutePath, type RouteId } from "@/content/routes";
import { workflowIntroduction, workflowLedger } from "@/content/workflow";

import { composeHomePageModel, getHomePageModel } from "./compose-home-page-model";

type HomePageSources = Parameters<typeof composeHomePageModel>[0];

function routeLink(routeId: RouteId) {
  const route = getRoute(routeId);
  return { href: resolveRoutePath(route.id), label: route.label };
}

function canonicalSources(): HomePageSources {
  const release = getCurrentReleasePresentation();

  return {
    claims: {
      disclosed: selectClaimDisclosuresForRoute("home"),
      verified: getVerifiedClaimsForRoute("/"),
    },
    copy: homePageContent,
    media: getMediaPresentationForRoute("/", "home-primary"),
    offers: getPricingOffers("home-summary"),
    product: {
      shortAnswer: productShortAnswer,
      situations: productSituations,
    },
    proofSequence: homeProofSequence,
    release,
    routes: {
      pricing: routeLink("pricing"),
      releaseAction: routeLink(release.cta.routeId),
      secondary: routeLink(homePageContent.secondaryCta.routeId),
      security: routeLink("security"),
      workflow: routeLink("workflow"),
    },
    workflow: {
      introduction: workflowIntroduction,
      stages: workflowLedger,
    },
  };
}

describe("Home composition over canonical content", () => {
  it("maps the real W03 producers into a bounded prelaunch presentation", () => {
    const model = getHomePageModel();

    expect(model.release).toMatchObject({
      artifactVerified: false,
      primaryAction: {
        disabled: true,
        intent: "trial-list",
      },
      state: "prelaunch",
    });
    expect(model.release.primaryAction.href).toBeUndefined();
    expect(model.preview).toMatchObject({
      kind: "product-preview",
      label: "Product preview",
      status: "approved",
    });
    expect(model.preview.facts.length).toBeGreaterThan(0);
    expect(model.bootSignal.stages.map((stage) => stage.id)).toEqual([
      "discover",
      "prepare",
      "publish",
      "observe",
    ]);
    expect(
      model.pricing.offers.every((offer) => offer.statusLabel === "Checkout unavailable"),
    ).toBe(true);
    expect(model.proof.items.at(-1)).toMatchObject({
      id: "current-product-media",
      stateLabel: "Reviewed",
    });
  });

  it("composes an enabled download only when an available artifact is verified", () => {
    const sources = canonicalSources();
    const model = composeHomePageModel({
      ...sources,
      release: {
        ...sources.release,
        approvedRelease: { version: "verified-test-artifact" },
        cta: {
          action: "download",
          label: "Download verified release",
          routeId: "download",
        },
        ctaEnabled: true,
        downloadAvailable: true,
        state: "available",
      },
      routes: {
        ...sources.routes,
        releaseAction: routeLink("download"),
      },
    });

    expect(model.release).toMatchObject({
      artifactVerified: true,
      primaryAction: {
        disabled: false,
        href: "/download",
        intent: "download",
      },
      state: "available",
    });
  });

  it("uses the W03 fail-closed media presentation without publishing media claims", () => {
    const sources = canonicalSources();
    const model = composeHomePageModel({
      ...sources,
      media: {
        content: {
          body: "A reviewed product image is not currently available.",
          label: "Product media unavailable",
        },
        media: null,
        status: "unavailable",
      },
    });

    expect(model.preview).toMatchObject({
      claimIds: [],
      facts: [],
      id: "home-media-unavailable",
      kind: "unavailable",
      status: "unavailable",
    });
    expect(model.proof.items.at(-1)).toMatchObject({
      claimIds: [],
      stateLabel: "Unavailable",
    });
  });
});

describe("Home composition fail-closed boundaries", () => {
  it("rejects media resolved for a different placement", () => {
    const sources = canonicalSources();
    const media = sources.media;
    if (media.status !== "approved") {
      throw new Error("The canonical Home media must be approved for this test.");
    }

    expect(() =>
      composeHomePageModel({
        ...sources,
        media: {
          media: { ...media.media, id: "different-media" },
          status: "approved",
        },
      }),
    ).toThrow(/requests media .* but the placement resolved different-media/);
  });

  it("rejects a media claim that is absent from the reviewed claim ledger", () => {
    const sources = canonicalSources();
    const media = sources.media;
    if (media.status !== "approved") {
      throw new Error("The canonical Home media must be approved for this test.");
    }

    expect(() =>
      composeHomePageModel({
        ...sources,
        media: {
          media: { ...media.media, claimIds: ["claim-not-in-ledger"] },
          status: "approved",
        },
      }),
    ).toThrow("Home composition references unpublished claim claim-not-in-ledger.");
  });

  it("rejects a verified-screenshot shape without complete capture provenance", () => {
    const sources = canonicalSources();
    const media = sources.media;
    if (media.status !== "approved") {
      throw new Error("The canonical Home media must be approved for this test.");
    }

    expect(() =>
      composeHomePageModel({
        ...sources,
        media: {
          media: {
            ...media.media,
            kind: "verified-screenshot",
            nativeVersion: "1.0.0",
            sourcePath: "/reviewed/product.png",
          },
          status: "approved",
        },
      }),
    ).toThrow("Verified screenshots require a source, native commit, version, and capture date.");
  });

  it("requires at least one reviewed pricing offer", () => {
    const sources = canonicalSources();

    expect(() => composeHomePageModel({ ...sources, offers: [] })).toThrow(
      "The Home pricing summary requires at least one reviewed offer.",
    );
  });

  it("requires all four Boot Signal stages", () => {
    const sources = canonicalSources();

    expect(() =>
      composeHomePageModel({
        ...sources,
        workflow: {
          ...sources.workflow,
          stages: sources.workflow.stages.filter((stage) => stage.id !== "observe"),
        },
      }),
    ).toThrow("Boot Signal requires the observe workflow stage.");
  });

  it("rejects proof copy without a bound claim", () => {
    const sources = canonicalSources();

    expect(() =>
      composeHomePageModel({
        ...sources,
        proofSequence: [{ claimIds: [], text: "Unbound proof must not publish." }],
      }),
    ).toThrow("Home composition references unpublished claim .");
  });
});
