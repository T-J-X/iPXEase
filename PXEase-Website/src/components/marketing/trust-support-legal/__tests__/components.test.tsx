import { render, screen, within } from "@testing-library/react";
import { describe, expect, it } from "vitest";

import { selectClaimDisclosuresForRoute, selectVerifiedClaimsForRoute } from "@/content/claims";
import { getLegalDocument, type LegalDocument } from "@/content/legal";
import { getRoute } from "@/content/routes";

import { EvidenceLedger } from "../EvidenceLedger";
import { LegalDocumentView } from "../LegalDocumentView";
import { SectionIndex } from "../SectionIndex";
import { SupportRouteList } from "../SupportRouteList";
import { TrustPageShell } from "../TrustPageShell";
import { createRouteMetadata } from "../route-metadata";

const REVIEW_INSTANT = new Date("2026-08-29T12:00:00+01:00");

const approvedDocument: LegalDocument = {
  slug: "privacy",
  routeId: "legal-privacy",
  title: "Synthetic approved privacy notice",
  sourcePath: "content/legal/privacy.synthetic-approved.md",
  status: "approved",
  version: "1.0-synthetic",
  effectiveDate: "2026-08-29",
  lastReviewedDate: "2026-08-29",
  nextReviewDate: "2027-08-29",
  qualifiedApprover: {
    name: "Synthetic Reviewer",
    role: "Synthetic legal reviewer",
    qualification: "Test fixture only",
    approvedAt: "2026-08-29",
  },
  approvalRequirement: "Synthetic fixture has no publication authority.",
};

describe("trust, support, and legal components", () => {
  it("renders the route shell with and without an evidence status", () => {
    const { rerender } = render(
      <TrustPageShell eyebrow="Trust boundary" intro="Current evidence only." title="Security">
        <p>Route content</p>
      </TrustPageShell>,
    );

    expect(screen.getByRole("main")).toHaveAttribute("id", "main-content");
    expect(screen.getByRole("heading", { level: 1, name: "Security" })).toBeVisible();
    expect(screen.queryByText("Current state")).not.toBeInTheDocument();

    rerender(
      <TrustPageShell
        eyebrow="Trust boundary"
        intro="Current evidence only."
        statusDetail="Reviewed today"
        statusLabel="Current state"
        statusState="success"
        title="Security"
      >
        <p>Route content</p>
      </TrustPageShell>,
    );

    expect(screen.getByText("Current state")).toBeVisible();
    expect(screen.getByText("Reviewed today")).toBeVisible();
  });

  it("renders compact contents navigation with default and reviewed labels", () => {
    const items = [
      { id: "scope", label: "Scope" },
      { id: "privacy", label: "Privacy" },
    ] as const;
    const { rerender } = render(<SectionIndex items={items} />);

    expect(screen.getByRole("navigation", { name: "On this page" })).toBeVisible();
    expect(screen.getByRole("link", { name: "Privacy" })).toHaveAttribute("href", "#privacy");

    rerender(<SectionIndex items={items} label="Document contents" />);
    expect(screen.getByRole("navigation", { name: "Document contents" })).toBeVisible();
  });

  it("labels verified and unavailable evidence with review provenance", () => {
    const verified = selectVerifiedClaimsForRoute("security", REVIEW_INSTANT);
    const limitations = selectClaimDisclosuresForRoute("support", REVIEW_INSTANT);
    const withNativeVersion = limitations.find((claim) => claim.nativeVersion !== null);
    const withoutNativeVersion = limitations.find((claim) => claim.nativeVersion === null);
    if (!withNativeVersion || !withoutNativeVersion) {
      throw new Error("Expected versioned and unversioned support evidence fixtures");
    }

    const { rerender } = render(
      <EvidenceLedger availability="available" claims={[verified[0]!]} />,
    );
    expect(screen.getByText("Verified")).toBeVisible();
    expect(screen.getByText(/Reviewed 29 August 2026/u)).toBeVisible();

    rerender(
      <EvidenceLedger
        availability="unavailable"
        claims={[withNativeVersion, withoutNativeVersion]}
      />,
    );
    expect(screen.getAllByText("Not qualified")).toHaveLength(2);
    expect(screen.getByText(new RegExp(withNativeVersion.nativeVersion ?? "", "u"))).toBeVisible();
  });

  it("uses route-owned defaults while allowing reviewed support destination copy", () => {
    const support = getRoute("support");
    const licensing = getRoute("support-licensing");
    render(
      <SupportRouteList
        destinations={[
          { route: support },
          {
            route: licensing,
            title: "Activation help",
            description: "Use the account boundary first.",
            ctaLabel: "Review activation help",
          },
        ]}
      />,
    );

    const cards = screen.getAllByRole("listitem");
    expect(within(cards[0]!).getByText(support.label)).toBeVisible();
    expect(within(cards[0]!).getByText(support.purpose)).toBeVisible();
    expect(within(cards[0]!).getByRole("link")).toHaveAttribute("href", support.path);
    expect(within(cards[1]!).getByText("Activation help")).toBeVisible();
    expect(within(cards[1]!).getByRole("link", { name: "Review activation help" })).toHaveAttribute(
      "href",
      licensing.path,
    );
  });

  it("renders each blocked legal gate without exposing draft body copy", () => {
    const draft = getLegalDocument("privacy");
    const { rerender } = render(
      <LegalDocumentView approvedDocument={null} document={draft}>
        <p>Draft body must remain hidden</p>
      </LegalDocumentView>,
    );

    expect(screen.getByText(/no current named qualified approval/iu)).toBeVisible();
    expect(screen.getAllByText("Not approved")).toHaveLength(2);
    expect(screen.queryByText("Draft body must remain hidden")).not.toBeInTheDocument();

    rerender(
      <LegalDocumentView
        approvedDocument={{ ...approvedDocument, sourcePath: "content/legal/other.md" }}
        document={approvedDocument}
      >
        <p>Approved body</p>
      </LegalDocumentView>,
    );
    expect(screen.getByText(/approved identity does not match/iu)).toBeVisible();

    rerender(<LegalDocumentView approvedDocument={approvedDocument} document={approvedDocument} />);
    expect(screen.getByText(/matching approved copy is unavailable/iu)).toBeVisible();
  });

  it("renders only exact approved legal copy with qualified-review dates", () => {
    render(
      <LegalDocumentView approvedDocument={approvedDocument} document={approvedDocument}>
        <section aria-label="Approved legal copy">Approved body</section>
      </LegalDocumentView>,
    );

    expect(screen.getByRole("region", { name: "Approved legal copy" })).toHaveTextContent(
      "Approved body",
    );
    expect(screen.getAllByText("29 August 2026")).toHaveLength(2);
    expect(screen.getByText("29 August 2027")).toBeVisible();
    expect(screen.getByText(/Synthetic Reviewer, Synthetic legal reviewer/iu)).toBeVisible();
  });

  it("maps canonical and private route metadata without fabricating URLs", () => {
    const security = createRouteMetadata("security");
    expect(security.alternates).toEqual({ canonical: expect.stringMatching(/\/security$/u) });
    expect(security.openGraph).toMatchObject({
      type: "website",
      url: expect.stringMatching(/\/security$/u),
    });
    expect(security.robots).toEqual({ index: true, follow: true });

    const account = createRouteMetadata("account");
    expect(account).not.toHaveProperty("alternates");
    expect(account.openGraph).not.toHaveProperty("url");
    expect(account.robots).toEqual({ index: false, follow: false });
  });
});
