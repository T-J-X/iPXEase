import { render, screen, within } from "@testing-library/react";
import { describe, expect, it } from "vitest";

// cspell:ignore Bazzite Cachy LTSC

import Loading from "@/app/(marketing)/(home)/loading";
import { HomeRoute, metadata } from "@/app/(marketing)/(home)/page";
import { homeBuyerJourneyContent, homePageContent, homePageLoadingContent } from "@/content/home";
import { getWorkflowStage } from "@/content/workflow";

import { getHomePageModel } from "./compose-home-page-model";
import { HomePage } from "./HomePage";
import { HomeProductPreviewPanel } from "./HomeProductPreview";
import { HomeReleaseAction } from "./HomeReleaseAction";
import { HomePricingSummary, HomeProductTruths } from "./HomeSections";
import styles from "./home.module.css";

function requireHTMLElement(element: Element | null, message: string): HTMLElement {
  if (!(element instanceof HTMLElement)) {
    throw new Error(message);
  }
  return element;
}

describe("Home route integration", () => {
  it("renders the complete mixed-scene buyer journey with release truth intact", () => {
    const model = getHomePageModel();
    const { container } = render(<HomeRoute />);
    const main = container.querySelector("main#main-content");

    expect(main).toHaveAttribute("data-marketing-route", "home");
    expect(main).toHaveAttribute("data-home-v3", "");
    expect(main?.querySelectorAll(":scope > section")).toHaveLength(11);
    expect(screen.getByRole("heading", { level: 1, name: model.hero.heading })).toBeVisible();
    expect(screen.getByText(homeBuyerJourneyContent.hero.definition)).toBeVisible();
    expect(screen.getByText(homeBuyerJourneyContent.hero.summary)).toBeVisible();
    expect(screen.queryByText(model.hero.summary)).not.toBeInTheDocument();
    expect(screen.getByLabelText("Current IPXEase release state")).toHaveTextContent("Prelaunch");

    const releaseActions = screen.getAllByText(model.release.primaryAction.label);
    expect(releaseActions).toHaveLength(2);
    releaseActions.forEach((action) => {
      expect(action.closest("a")).toHaveAttribute("aria-disabled", "true");
    });
    expect(screen.getByRole("link", { name: homePageContent.primaryCta.label })).toHaveAttribute(
      "href",
      "/workflow",
    );
    expect(
      screen.queryByRole("link", { name: homePageContent.secondaryCta.label }),
    ).not.toBeInTheDocument();
    expect(
      screen.getByRole("heading", {
        level: 2,
        name: homeBuyerJourneyContent.hero.previewHeading,
      }),
    ).toBeVisible();
    expect(screen.getByText(model.preview.longDescription)).toBeVisible();
    expect(container.querySelector("[data-home-screenshot-slot]")).not.toBeNull();

    const operatingSystems = screen.getByRole("list", { name: "Operating system families" });
    expect(within(operatingSystems).getByText("Windows")).toBeVisible();
    expect(within(operatingSystems).getByText("Ubuntu")).toBeVisible();
    expect(within(operatingSystems).getByText("Fedora")).toBeVisible();
    expect(within(operatingSystems).getByText("Arch Linux")).toBeVisible();
    expect(within(operatingSystems).getByText("Bazzite")).toBeVisible();
    expect(within(operatingSystems).getByText("CachyOS")).toBeVisible();
    expect(
      screen.queryByRole("button", { name: "Pause Operating system families" }),
    ).not.toBeInTheDocument();

    const featureRail = screen.getByRole("list", { name: "IPXEase product features" });
    expect(within(featureRail).getByText("Inspect source media")).toBeVisible();
    expect(within(featureRail).getByText("Stop and reconcile explicitly")).toBeVisible();
    expect(
      screen.queryByRole("button", { name: "Pause IPXEase product features" }),
    ).not.toBeInTheDocument();
    const productPreview = requireHTMLElement(
      container.querySelector('[data-media-kind="product-preview"]'),
      "The Home route must render its approved conceptual media.",
    );
    expect(
      within(productPreview)
        .getAllByRole("listitem")
        .map((item) => item.textContent),
    ).toHaveLength(5);
    expect(within(productPreview).getByText("Source media")).toBeVisible();
    expect(within(productPreview).getByText("Mac host · IPXEase control plane")).toBeVisible();
    expect(within(productPreview).getAllByText("Existing router")).toHaveLength(2);
    expect(within(productPreview).getByText("Separate x86 target")).toBeVisible();
    expect(within(productPreview).getByText("Session evidence")).toBeVisible();
    expect(productPreview.querySelectorAll("dl")).toHaveLength(2);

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

    const workflow = screen.getByRole("region", {
      name: homeBuyerJourneyContent.workflow.heading,
    });
    expect(workflow.querySelectorAll(`.${styles.workflowStep}`)).toHaveLength(3);
    expect(within(workflow).getByText("Inspect and Prepare")).toBeVisible();
    expect(within(workflow).getByText("Publish and Start")).toBeVisible();
    expect(within(workflow).getByText("Observe, Stop and Reconcile")).toBeVisible();
    expect(workflow.querySelectorAll(`.${styles.workflowDecisionCopy}`)).toHaveLength(3);
    expect(within(workflow).queryByText("Next Safe Action")).not.toBeInTheDocument();

    const comparison = screen.getByRole("region", {
      name: homeBuyerJourneyContent.gates.heading,
    });
    expect(within(comparison).getByText(homeBuyerJourneyContent.gates.adHocHeading)).toBeVisible();
    expect(
      within(comparison).getByText(homeBuyerJourneyContent.gates.managedHeading),
    ).toBeVisible();
    expect(within(comparison).getByText(/Preflight a sealed generation/)).toBeVisible();

    const qualification = screen.getByRole("region", {
      name: homeBuyerJourneyContent.qualification.heading,
    });
    expect(within(qualification).getByText("Ubuntu 24.04.4 Desktop amd64")).toBeVisible();
    expect(
      within(qualification).getByText("Windows 11 IoT Enterprise LTSC 2024 x64"),
    ).toBeVisible();
    expect(
      within(qualification).getByText("Physical-client acceptance remains open."),
    ).toBeVisible();
    expect(
      within(qualification).getByText("Secure Boot remains unsupported for production."),
    ).toBeVisible();
    expect(
      within(qualification).getByText(/fleet scale and throughput remain unqualified/),
    ).toBeVisible();

    expect(screen.getByText("£0")).toBeVisible();
    expect(screen.getByText("£99")).toBeVisible();
    expect(screen.getAllByText("Checkout unavailable")).toHaveLength(4);

    expect(
      screen.getByRole("link", { name: homeBuyerJourneyContent.availability.releaseLinkLabel }),
    ).toHaveAttribute("href", "/download");
    expect(screen.queryByRole("link", { name: /Download IPXEase/i })).not.toBeInTheDocument();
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
    const emptyPreview = requireHTMLElement(
      container.querySelector('[data-media-kind="product-preview"]'),
      "The no-facts fixture must retain its media shell.",
    );
    expect(emptyPreview.querySelector("ol")).not.toBeInTheDocument();
    expect(emptyPreview.querySelector("dl")).not.toBeInTheDocument();
    expect(within(emptyPreview).queryByText("MAC / CONTROL PLANE")).toBeNull();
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

  it("keeps unavailable and verified media out of the conceptual-control rendering", () => {
    const model = getHomePageModel();
    const unavailableMedia = {
      ...model.preview,
      claimIds: [],
      facts: [],
      id: "unavailable-home-media",
      kind: "unavailable" as const,
      label: "Product media unavailable",
      status: "unavailable" as const,
      summary: "No reviewed media is available for this placement.",
      title: "No reviewed product media",
    };
    const { container, rerender } = render(
      <HomeProductPreviewPanel
        headingLevel="h3"
        media={unavailableMedia}
        titleId="unavailable-preview-title"
      />,
    );

    const unavailable = requireHTMLElement(
      container.querySelector('[data-media-kind="unavailable"]'),
      "Unavailable media must retain a truthful copy-only shell.",
    );
    expect(unavailable.querySelector("ol, dl, img")).not.toBeInTheDocument();
    expect(within(unavailable).queryByText("One route. Each handoff visible.")).toBeNull();

    const verifiedMedia = {
      ...model.preview,
      alt: "Reviewed IPXEase native app capture.",
      capturedAt: "2026-08-31T12:00:00Z",
      facts: [],
      id: "verified-home-media",
      kind: "verified-screenshot" as const,
      label: "Verified screenshot",
      nativeCommit: "0123456789abcdef",
      nativeVersion: "1.0.0 (100)",
      sourcePath: "/brand/icons/apple-touch-icon-180.png",
      title: "Reviewed native capture",
    };
    rerender(
      <HomeProductPreviewPanel
        headingLevel="h3"
        media={verifiedMedia}
        titleId="verified-preview-title"
      />,
    );

    const verified = requireHTMLElement(
      container.querySelector('[data-media-kind="verified-screenshot"]'),
      "Verified media must retain its screenshot shell.",
    );
    expect(within(verified).getByRole("img", { name: verifiedMedia.alt })).toHaveAttribute(
      "src",
      expect.stringContaining("apple-touch-icon-180.png"),
    );
    expect(verified.querySelector("ol, dl")).not.toBeInTheDocument();
    expect(within(verified).queryByText("Prepared → published → observed")).toBeNull();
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
