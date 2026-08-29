import { fireEvent, render, screen } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";

import LegalError from "@/app/(marketing)/legal/error";
import LegalPage, {
  generateMetadata as generateLegalMetadata,
  generateStaticParams,
} from "@/app/(marketing)/legal/[slug]/page";
import SecurityError from "@/app/(marketing)/security/error";
import SecurityPage from "@/app/(marketing)/security/page";
import SupportError from "@/app/(marketing)/support/error";
import SupportContactPage from "@/app/(marketing)/support/contact/page";
import LicensingSupportPage from "@/app/(marketing)/support/licensing/page";
import SupportPage from "@/app/(marketing)/support/page";

vi.mock("@/components/error-states/RouteErrorState", () => ({
  RouteErrorState: ({
    description,
    retry,
    supportHref,
    title,
  }: {
    readonly description?: string;
    readonly retry: () => void;
    readonly supportHref?: string;
    readonly title?: string;
  }) => (
    <section>
      <h1 tabIndex={-1}>{title}</h1>
      <p>{description}</p>
      <button type="button" onClick={retry}>
        Try again
      </button>
      <a href={supportHref}>Go to support</a>
    </section>
  ),
}));

describe("public trust, support, and legal route shells", () => {
  it("renders current security evidence and a gated reporting path", () => {
    render(<SecurityPage />);

    expect(
      screen.getByRole("heading", { level: 1, name: "Security claims need current evidence" }),
    ).toBeVisible();
    expect(screen.getByRole("heading", { name: "The local network boundary" })).toBeVisible();
    expect(screen.getAllByText("Verified").length).toBeGreaterThan(0);
    expect(screen.getByText("Security contact collection is gated")).toBeVisible();
    expect(screen.getByRole("link", { name: "blocked contact state" })).toHaveAttribute(
      "href",
      "/support/contact?topic=security-concern",
    );
  });

  it("renders support routing, FAQs, and current prelaunch limitations", () => {
    render(<SupportPage />);

    expect(
      screen.getByRole("heading", { level: 1, name: "Start with the boundary you can see" }),
    ).toBeVisible();
    expect(screen.getByRole("heading", { name: "Choose the narrowest path" })).toBeVisible();
    expect(screen.getByRole("heading", { name: "Common questions" })).toBeVisible();
    expect(screen.getByText(/Current release state: prelaunch/iu)).toBeVisible();
    expect(screen.getByRole("link", { name: "Review contact support" })).toHaveAttribute(
      "href",
      "/support/contact",
    );
  });

  it("renders licensing recovery without creating entitlement or release authority", () => {
    render(<LicensingSupportPage />);

    expect(
      screen.getByRole("heading", {
        level: 1,
        name: "Activation starts rights; it does not erase your work",
      }),
    ).toBeVisible();
    expect(screen.getByRole("heading", { name: "Do not paste a full key" })).toBeVisible();
    expect(screen.getByText("No public artifact is approved")).toBeVisible();
    expect(screen.getAllByText("Not qualified").length).toBeGreaterThan(0);
  });

  it("keeps contact collection blocked for valid, unknown, and polluted topic parameters", async () => {
    const cases = [
      { topic: "security-concern" },
      { topic: "unknown-topic" },
      { topic: ["security-concern", "billing-purchase"] },
    ];
    const pages = await Promise.all(
      cases.map((parameters) => SupportContactPage({ searchParams: Promise.resolve(parameters) })),
    );

    for (const page of pages) {
      const { unmount } = render(page);
      expect(screen.getByText("Collection blocked")).toBeVisible();
      expect(screen.getByText("Contact collection is not available yet")).toBeVisible();
      expect(
        screen.queryByRole("button", { name: "Submit support request" }),
      ).not.toBeInTheDocument();
      expect(screen.getByText(/Attachments are not accepted at launch/iu)).toBeVisible();
      unmount();
    }
  });

  it("generates only registered legal paths and blocks indexing for unpublished documents", async () => {
    expect(generateStaticParams()).toEqual([
      { slug: "privacy" },
      { slug: "terms" },
      { slug: "eula" },
      { slug: "refunds" },
    ]);

    const metadata = await generateLegalMetadata({
      params: Promise.resolve({ slug: "privacy" }),
    });
    expect(metadata.robots).toEqual({ index: false, follow: true, nocache: true });

    render(await LegalPage({ params: Promise.resolve({ slug: "privacy" }) }));
    expect(screen.getByRole("heading", { level: 1, name: "Privacy notice" })).toBeVisible();
    expect(screen.getByText("This legal document is not published")).toBeVisible();
    expect(screen.getByRole("heading", { name: "Approval needed" })).toBeVisible();
  });

  it("returns the framework 404 boundary for an unknown legal slug", async () => {
    await expect(
      generateLegalMetadata({ params: Promise.resolve({ slug: "security" }) }),
    ).rejects.toMatchObject({ digest: expect.stringContaining("404") });
  });

  it("renders reviewed recovery copy for every route error without exposing raw errors", () => {
    const cases = [
      {
        Component: SecurityError,
        title: "Security evidence stopped safely",
      },
      {
        Component: SupportError,
        title: "Support stopped safely",
      },
      {
        Component: LegalError,
        title: "Legal publication stopped safely",
      },
    ] as const;

    for (const { Component, title } of cases) {
      const reset = vi.fn<() => void>();
      const error = Object.assign(new Error("private synthetic failure"), {
        digest: "safe_public_reference_0001",
      });
      const { unmount } = render(<Component error={error} reset={reset} />);

      expect(screen.getByRole("heading", { level: 1, name: title })).toHaveAttribute(
        "tabindex",
        "-1",
      );
      expect(screen.queryByText("private synthetic failure")).not.toBeInTheDocument();
      fireEvent.click(screen.getByRole("button", { name: "Try again" }));
      expect(reset).toHaveBeenCalledOnce();
      unmount();
    }
  });
});
