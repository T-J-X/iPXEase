import { cleanup, fireEvent, render, screen } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";

import ProductError from "@/app/(marketing)/product/error";
import ProductLoading from "@/app/(marketing)/product/loading";
import ProductPage from "@/app/(marketing)/product/page";
import WorkflowError from "@/app/(marketing)/workflow/error";
import WorkflowLoading from "@/app/(marketing)/workflow/loading";
import WorkflowPage from "@/app/(marketing)/workflow/page";

import type { ProductExperienceModel, ProductMedia } from "../content-seams";
import { productRouteDocument, workflowRouteDocument } from "../content-seams";
import { EvidenceReferences, InlineEvidenceReferences } from "../evidence-references";
import { ActionCluster } from "../experience-elements";
import { ExperienceStatus, statusStateForTone } from "../experience-status";
import { ProductExperience } from "../product-experience";
import { VersionedProductFigure } from "../versioned-product-figure";

type ApprovedProductMedia = Extract<ProductMedia, { status: "approved" }>;
type UnavailableProductMedia = Extract<ProductMedia, { status: "unavailable" }>;

function approvedProductMedia(): ApprovedProductMedia {
  const media = productRouteDocument.content.hero.media;
  if (media.status !== "approved") {
    throw new Error("The real W03 product preview must remain approved presentation media");
  }
  return media;
}

function approvedMediaWith(overrides: Partial<ApprovedProductMedia>): ApprovedProductMedia {
  return { ...approvedProductMedia(), ...overrides };
}

function unavailableMediaWith(
  overrides: Partial<UnavailableProductMedia> = {},
): UnavailableProductMedia {
  const source = approvedProductMedia();
  return {
    status: "unavailable",
    id: source.id,
    kind: "unavailable",
    approval: "unavailable",
    title: source.title,
    alt: source.alt,
    caption: source.caption,
    uiGeneration: null,
    sourcePath: null,
    nativeVersion: null,
    reviewedAt: null,
    expiresAt: null,
    chapterId: null,
    evidence: source.evidence,
    ...overrides,
  };
}

afterEach(cleanup);

describe("W09 route presentations", () => {
  it("renders both real W03 page documents without publishing disabled structured data", () => {
    const product = render(<ProductPage />);

    expect(product.container.querySelector('main[data-route="/product"]')).not.toBeNull();
    expect(
      screen.getByRole("heading", {
        level: 1,
        name: productRouteDocument.content.hero.title,
      }),
    ).toBeInTheDocument();
    expect(product.container.querySelectorAll('script[type="application/ld+json"]')).toHaveLength(
      0,
    );
    product.unmount();

    const workflow = render(<WorkflowPage />);

    expect(workflow.container.querySelector('main[data-route="/workflow"]')).not.toBeNull();
    expect(
      screen.getByRole("heading", {
        level: 1,
        name: workflowRouteDocument.content.hero.title,
      }),
    ).toBeInTheDocument();
    expect(workflow.container.querySelectorAll('script[type="application/ld+json"]')).toHaveLength(
      0,
    );
  });

  it("keeps each route's complete real presentation inside its loading fallback", () => {
    const product = render(<ProductLoading />);

    expect(screen.getByText("Refreshing reviewed product evidence…")).toBeInTheDocument();
    expect(product.container.querySelector('main[data-route="/product"]')).not.toBeNull();
    product.unmount();

    const workflow = render(<WorkflowLoading />);

    expect(screen.getByText("Refreshing reviewed workflow evidence…")).toBeInTheDocument();
    expect(workflow.container.querySelector('main[data-route="/workflow"]')).not.toBeNull();
  });

  it("fails both route boundaries closed and exposes only bounded recovery actions", () => {
    const reset = vi.fn<() => void>();
    const privateError = Object.assign(new Error("private producer detail"), {
      digest: "private-digest",
    });
    const product = render(<ProductError error={privateError} reset={reset} />);

    expect(screen.getByRole("alert")).toHaveTextContent(
      "Product evidence is temporarily unavailable",
    );
    expect(screen.queryByText(/private producer detail|private-digest/u)).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Retry this route" }));
    expect(reset).toHaveBeenCalledOnce();
    expect(screen.getByRole("link", { name: "Open support" })).toHaveAttribute("href", "/support");
    product.unmount();

    render(<WorkflowError error={privateError} reset={reset} />);

    expect(screen.getByRole("alert")).toHaveTextContent(
      "Workflow evidence is temporarily unavailable",
    );
    expect(screen.getByRole("link", { name: "Return to the product overview" })).toHaveAttribute(
      "href",
      "/product",
    );
  });
});

describe("W09 evidence and status presentations", () => {
  const localReference = productRouteDocument.content.hero.evidence[0]!;
  const linkedReference = {
    ...localReference,
    href: "https://example.com/reviewed-evidence",
  };

  it("omits empty evidence and distinguishes local records from reviewed links", () => {
    const view = render(<EvidenceReferences references={[]} />);

    expect(view.container).toBeEmptyDOMElement();

    view.rerender(<EvidenceReferences references={[localReference]} />);
    const defaultClassName = view.container.firstElementChild?.className;
    expect(view.container.querySelector("a")).toBeNull();
    expect(
      view.container.querySelector(`[data-claim-id="${localReference.claimId}"]`),
    ).toHaveAttribute("data-evidence-id", localReference.evidenceId);

    view.rerender(<EvidenceReferences density="compact" references={[linkedReference]} />);
    expect(view.container.firstElementChild?.className).not.toBe(defaultClassName);
    expect(
      screen.getByRole("link", { name: new RegExp(localReference.label, "u") }),
    ).toHaveAttribute("href", linkedReference.href);
  });

  it("keeps inline evidence absent when empty and labelled when present", () => {
    const view = render(<InlineEvidenceReferences references={[]} />);

    expect(view.container).toBeEmptyDOMElement();
    view.rerender(<InlineEvidenceReferences references={[linkedReference]} />);

    expect(screen.getByText("Evidence")).toBeInTheDocument();
    expect(
      screen.getByRole("link", { name: new RegExp(localReference.label, "u") }),
    ).toHaveAttribute("href", linkedReference.href);
  });

  it.each([
    ["verified", "success"],
    ["attention", "warning"],
    ["blocked", "danger"],
    ["unavailable", "danger"],
    ["signal", "signal"],
    ["unknown", "neutral"],
  ] as const)("maps the %s tone to the %s state", (tone, expectedState) => {
    expect(statusStateForTone(tone)).toBe(expectedState);
  });

  it("renders the mapped state together with its textual label", () => {
    render(<ExperienceStatus label="Unavailable evidence" tone="unavailable" />);

    expect(screen.getByText("Unavailable evidence").closest("[data-state]")).toHaveAttribute(
      "data-state",
      "danger",
    );
  });
});

describe("W09 versioned media branches", () => {
  const sourceMedia = approvedProductMedia();

  it("renders the real concept preview with version and review metadata", () => {
    const view = render(<VersionedProductFigure media={sourceMedia} />);
    const figure = view.container.querySelector("figure");

    expect(figure).toHaveAttribute("data-media-kind", "product-preview");
    expect(figure).toHaveAttribute("data-media-approval", "concept-only");
    expect(figure).toHaveAttribute("data-ui-generation", sourceMedia.uiGeneration);
    expect(screen.getByText(sourceMedia.reviewedAt!)).toHaveAttribute(
      "datetime",
      sourceMedia.reviewedAt,
    );
    expect(screen.getByText(sourceMedia.expiresAt!)).toHaveAttribute(
      "datetime",
      sourceMedia.expiresAt,
    );
  });

  it("renders an unavailable record as labelled copy without fake media", () => {
    const unavailable = unavailableMediaWith({
      evidence: [],
    });
    const view = render(<VersionedProductFigure media={unavailable} />);

    expect(view.container.querySelector("figure")).toHaveAttribute(
      "data-media-kind",
      "unavailable",
    );
    expect(view.container.querySelector("img")).toBeNull();
    expect(view.container.querySelector("[data-ui-generation]")).toBeNull();
    expect(view.container.querySelector("time")).toBeNull();
  });

  it("normalises every approved screenshot path and falls back when its source is absent", () => {
    const verified = approvedMediaWith({
      kind: "verified-screenshot",
      approval: "screenshot-and-caption",
      sourcePath: "public/media/verified.png",
      nativeVersion: "IPXEase native 1.0",
      reviewedAt: null,
      expiresAt: null,
    });
    const view = render(<VersionedProductFigure media={verified} />);
    const decodedSource = () =>
      decodeURIComponent(view.container.querySelector("img")?.getAttribute("src") ?? "");

    expect(decodedSource()).toContain("/media/verified.png");
    expect(screen.getByText("IPXEase native 1.0")).toBeInTheDocument();

    view.rerender(
      <VersionedProductFigure
        media={approvedMediaWith({ ...verified, sourcePath: "/media/absolute.png" })}
      />,
    );
    expect(decodedSource()).toContain("/media/absolute.png");

    view.rerender(
      <VersionedProductFigure
        media={approvedMediaWith({ ...verified, sourcePath: "media/relative.png" })}
      />,
    );
    expect(decodedSource()).toContain("/media/relative.png");

    view.rerender(
      <VersionedProductFigure media={approvedMediaWith({ ...verified, sourcePath: null })} />,
    );
    expect(view.container.querySelector("img")).toBeNull();
    expect(view.container.querySelector("figure")).toHaveTextContent(sourceMedia.caption);
  });
});

describe("W09 optional presentation actions", () => {
  it("renders enabled actions as links and unavailable actions as disabled copy", () => {
    const action = productRouteDocument.content.hero.primaryAction;
    const view = render(<ActionCluster primary={{ ...action, enabled: true }} />);

    expect(screen.getByRole("link", { name: new RegExp(action.label, "u") })).toHaveAttribute(
      "href",
      action.href,
    );

    view.rerender(<ActionCluster primary={{ ...action, enabled: false }} />);
    expect(screen.queryByRole("link")).not.toBeInTheDocument();
    expect(view.container.querySelector('[aria-disabled="true"]')).toHaveTextContent(action.label);
  });

  it("does not invent a destination for a real question without a next action", () => {
    const firstQuestion = productRouteDocument.content.questions[0]!;
    const content: ProductExperienceModel = {
      ...productRouteDocument.content,
      questions: [
        { ...firstQuestion, nextAction: null },
        ...productRouteDocument.content.questions.slice(1),
      ],
    };
    render(<ProductExperience content={content} />);

    const disclosure = screen.getByText(firstQuestion.question).closest("details");
    expect(disclosure).not.toBeNull();
    expect(disclosure?.querySelector("a")).toBeNull();
  });
});
