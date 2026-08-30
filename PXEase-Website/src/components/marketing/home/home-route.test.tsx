import { render, screen, within } from "@testing-library/react";
import { describe, expect, it } from "vitest";

import Loading from "@/app/(marketing)/(home)/loading";
import { HomeRoute, metadata } from "@/app/(marketing)/(home)/page";
import { homePageContent, homePageLoadingContent } from "@/content/home";
import { getWorkflowStage } from "@/content/workflow";

import { getHomePageModel } from "./compose-home-page-model";
import { HomePage } from "./HomePage";
import { HomeProductPreviewPanel } from "./HomeProductPreview";
import { HomeReleaseAction } from "./HomeReleaseAction";
import { HomePricingSummary, HomeProductTruths } from "./HomeSections";
import styles from "./home.module.css";

describe("Home route integration", () => {
  it("renders the concise W02/W03/W04/W11 composition with release truth intact", () => {
    const model = getHomePageModel();
    const { container } = render(<HomeRoute />);
    const main = container.querySelector("main#main-content");

    expect(main).toHaveAttribute("data-marketing-route", "home");
    expect(main).toHaveAttribute("data-home-v2", "");
    expect(main?.querySelectorAll(":scope > section")).toHaveLength(4);
    expect(screen.getByRole("heading", { level: 1, name: model.hero.heading })).toBeVisible();
    expect(
      screen.getByText("Swift-native Mac GUI/control plane for Windows + Linux network boot."),
    ).toBeVisible();
    expect(screen.getByLabelText("Current IPXEase release state")).toHaveTextContent("Prelaunch");

    expect(screen.getByRole("link", { name: homePageContent.primaryCta.label })).toHaveAttribute(
      "href",
      "/workflow",
    );
    expect(screen.getByRole("link", { name: homePageContent.secondaryCta.label })).toHaveAttribute(
      "href",
      "/product",
    );
    expect(container.querySelector('a[href*="download" i]')).not.toBeInTheDocument();
    expect(container.querySelector('a[aria-disabled="true"]')).not.toBeInTheDocument();

    const authorityMap = screen.getByRole("figure", {
      name: model.bootSignal.title,
    });
    expect(authorityMap).toHaveAttribute("data-home-authority-layout", "intrinsic");
    expect(authorityMap).toHaveAttribute("data-host-context", "laptop");
    expect(authorityMap).toHaveAttribute("data-selected-route", "windows");
    expect(within(authorityMap).getByText("DHCP leases")).toBeVisible();
    expect(within(authorityMap).getByText("Windows x86 route")).toBeVisible();
    expect(within(authorityMap).getByText("Linux x86 route")).toBeVisible();
    expect(
      within(authorityMap).getByText("One selected illustration · not a concurrent-client claim."),
    ).toBeVisible();
    expect(container.querySelector("[data-home-hero-signal]")).toHaveAttribute(
      "aria-hidden",
      "true",
    );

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
    const stopReconcile = getWorkflowStage("diagnose-recover");
    const terminal = bootSignal.querySelector('[data-boot-terminal-id="stop-reconcile"]');
    if (!(terminal instanceof HTMLElement)) {
      throw new Error("The Home Boot Signal must end with the Stop/Reconcile terminal.");
    }
    expect(within(terminal).getByRole("heading", { level: 3 })).toHaveTextContent(
      stopReconcile.title,
    );
    expect(terminal).toHaveTextContent(stopReconcile.purpose);
    expect(terminal).toHaveTextContent(stopReconcile.evidence);
    expect(bootSignal.querySelectorAll("[data-boot-acquisition-segment]")).toHaveLength(5);
    expect(bootSignal.querySelector("[data-boot-hardware-context]")).toContainElement(authorityMap);
    expect(bootSignal.querySelector("[data-boot-media]")).not.toBeInTheDocument();
    expect(bootSignal.querySelector("[data-boot-aperture]")).not.toBeInTheDocument();
    expect(container.querySelectorAll("[data-home-authority-layout='intrinsic']")).toHaveLength(1);
    expect(bootSignal.querySelector("figure figure")).not.toBeInTheDocument();

    const comparison = screen.getByRole("region", {
      name: "Keep the prepared path. Leave the USB loop behind.",
    });
    expect(within(comparison).getByText("Removable-media loop")).toBeVisible();
    expect(within(comparison).getByText("Bounded network publication")).toBeVisible();
    expect(within(comparison).getByText("Publish and Start")).toBeVisible();
    expect(within(comparison).getByText("Stop and reconcile")).toBeVisible();
    expect(
      screen.getByRole("heading", {
        level: 2,
        name: homePageContent.closing.heading,
      }),
    ).toBeVisible();
    expect(screen.getAllByText(homePageContent.closing.body)).toHaveLength(1);

    expect(metadata).toMatchObject({
      description:
        "Turn a Mac into a network-boot control room for prepared Windows and Linux media, explicit service control, x86 PC evidence and router-owned DHCP leases.",
      robots: { follow: true, index: true },
      title: { absolute: "IPXEase | Windows + Linux network boot from macOS" },
    });
  });

  it("preserves the complete static Home route while announcing loading", () => {
    const model = getHomePageModel();
    const { container } = render(<Loading />);

    expect(screen.getByRole("status")).toHaveTextContent(homePageLoadingContent.label);
    expect(screen.getByRole("status")).toHaveAttribute("data-preserve-layout", "true");
    expect(container.querySelectorAll("main#main-content")).toHaveLength(1);
    expect(screen.getByRole("heading", { level: 1, name: model.hero.heading })).toBeVisible();
    expect(container.querySelector("[data-home-authority-layout='intrinsic']")).toBeInTheDocument();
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
