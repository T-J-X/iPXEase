import { render, screen, within } from "@testing-library/react";
import { describe, expect, it } from "vitest";

import Loading from "@/app/(marketing)/(home)/loading";
import { HomeRoute, metadata } from "@/app/(marketing)/(home)/page";
import { homePageLoadingContent } from "@/content/home";

import { getHomePageModel } from "./compose-home-page-model";
import { HomePage } from "./HomePage";
import { HomeProductPreviewPanel } from "./HomeProductPreview";
import { HomeReleaseAction } from "./HomeReleaseAction";
import { HomePricingSummary, HomeProductTruths } from "./HomeSections";
import styles from "./home.module.css";

describe("Home route integration", () => {
  it("renders the real W02/W03/W04/W11 composition with release truth intact", () => {
    const model = getHomePageModel();
    const { container } = render(<HomeRoute />);
    const main = container.querySelector("main#main-content");

    expect(main).toHaveAttribute("data-marketing-route", "home");
    expect(
      screen.getByRole("heading", { level: 1, name: "Make network boot make sense" }),
    ).toBeVisible();
    expect(screen.getByLabelText("Current IPXEase release state")).toHaveTextContent("Prelaunch");

    const disabledActions = container.querySelectorAll('a[aria-disabled="true"]:not([href])');
    expect(disabledActions).toHaveLength(2);
    expect(container.querySelector('a[href*="download" i]')).not.toBeInTheDocument();

    const bootSignal = container.querySelector<HTMLElement>("[data-boot-signal-root]");
    if (!bootSignal) {
      throw new Error("The Home route must render the canonical W11 Boot Signal root.");
    }
    expect(bootSignal).toHaveAccessibleName(model.bootSignal.title);
    expect(styles.bootSignal).toBeDefined();
    if (!styles.bootSignal) {
      throw new Error("The Home Boot Signal theme class must be defined.");
    }
    expect(bootSignal).toHaveClass(styles.bootSignal);
    const evidencePath = within(bootSignal).getByRole("list", { name: "Boot evidence path" });
    expect(
      within(evidencePath)
        .getAllByRole("heading", { level: 3 })
        .map((heading) => heading.textContent),
    ).toEqual(model.bootSignal.stages.map((stage) => stage.label));
    expect(evidencePath.querySelectorAll("[data-boot-stage-id]")).toHaveLength(4);
    expect(bootSignal.querySelector("[data-boot-aperture]")).toHaveAttribute("aria-hidden", "true");
    expect(bootSignal.querySelector("[data-boot-media-layout]")).toHaveAttribute(
      "data-boot-media-layout",
      "intrinsic",
    );
    expect(container.querySelector("[data-home-hero-signal]")).toHaveAttribute(
      "aria-hidden",
      "true",
    );

    expect(screen.getAllByText("Product preview").length).toBeGreaterThanOrEqual(2);
    expect(screen.getAllByRole("figure")).toHaveLength(2);
    expect(container.querySelectorAll('svg[aria-label="IPXEase"]').length).toBeGreaterThan(0);

    expect(screen.getByRole("link", { name: model.workflow.workflowLabel })).toHaveAttribute(
      "href",
      "/workflow",
    );
    expect(screen.getByRole("link", { name: model.pricing.pricingLabel })).toHaveAttribute(
      "href",
      "/pricing",
    );
    expect(screen.getByRole("link", { name: model.proof.securityLabel })).toHaveAttribute(
      "href",
      "/security",
    );

    expect(metadata).toMatchObject({
      description:
        "IPXEase is a native Mac control room that separates media preparation, publication and observed network-boot evidence. Currently in prelaunch.",
      robots: { follow: true, index: true },
      title: { absolute: "IPXEase | Native network-boot control for macOS" },
    });
  });

  it("preserves the complete static Home route while announcing loading", () => {
    const { container } = render(<Loading />);

    expect(screen.getByRole("status")).toHaveTextContent(homePageLoadingContent.label);
    expect(screen.getByRole("status")).toHaveAttribute("data-preserve-layout", "true");
    expect(container.querySelectorAll("main#main-content")).toHaveLength(1);
    expect(
      screen.getByRole("heading", { level: 1, name: "Make network boot make sense" }),
    ).toBeVisible();
  });

  it("renders optional summaries, empty media facts, and both release-action branches", () => {
    const model = getHomePageModel();
    const mediaWithoutFacts = {
      ...model.preview,
      facts: [],
      id: "product preview / no facts",
    };

    const { container } = render(
      <>
        <HomeProductPreviewPanel
          headingLevel="h3"
          media={mediaWithoutFacts}
          titleId="empty-preview-title"
        />
        <HomeReleaseAction
          action={{
            disabled: false,
            href: "/download",
            intent: "download",
            label: "Download verified release",
          }}
        />
        <HomeReleaseAction
          action={{
            disabled: false,
            intent: "release-updates",
            label: "Unavailable destination",
          }}
        />
        <HomeProductTruths
          productTruths={{
            ...model.productTruths,
            summary: "Product-truth summary for the optional presentation branch.",
          }}
        />
        <HomePricingSummary
          pricing={{
            ...model.pricing,
            summary: "Pricing summary for the optional presentation branch.",
          }}
        />
      </>,
    );

    expect(screen.getByRole("heading", { level: 3, name: model.preview.title })).toBeVisible();
    expect(
      container.querySelector("#empty-preview-title")?.closest("div")?.querySelector("dl"),
    ).not.toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Download verified release" })).toHaveAttribute(
      "href",
      "/download",
    );
    expect(screen.getByText("Unavailable destination").closest("a")).toHaveAttribute(
      "aria-disabled",
      "true",
    );
    expect(
      screen.getByText("Product-truth summary for the optional presentation branch."),
    ).toBeVisible();
    expect(screen.getByText("Pricing summary for the optional presentation branch.")).toBeVisible();
  });

  it("refuses to render a page whose release state and action disagree", () => {
    const model = getHomePageModel();
    const unsafeModel = {
      ...model,
      release: {
        ...model.release,
        primaryAction: {
          disabled: false,
          href: "/download",
          intent: "download" as const,
          label: "Unsafe download",
        },
      },
    };

    expect(() => render(<HomePage bootSignal={null} model={unsafeModel} />)).toThrow(
      /Unsafe home-page content/,
    );
  });
});
