import { fireEvent, render, screen, within } from "@testing-library/react";
import { describe, expect, it } from "vitest";

import { selectClaimDisclosuresForRoute, selectVerifiedClaimsForRoute } from "@/content/claims";
import { getLegalDocument, type LegalDocument } from "@/content/legal";
import { getRoute } from "@/content/routes";
import type { ThirdPartyNoticePublication } from "@/content/third-party-notices";

import { EvidenceFolio, EvidenceLedger } from "../EvidenceLedger";
import { LegalDocumentView } from "../LegalDocumentView";
import { SecurityBoundaryFigure } from "../SecurityBoundaryFigure";
import { SectionIndex } from "../SectionIndex";
import { SupportRouteList } from "../SupportRouteList";
import { ThirdPartyNoticesView } from "../ThirdPartyNoticesView";
import { TrustPageShell } from "../TrustPageShell";
import { TrustSection } from "../TrustSection";
import { createRouteMetadata } from "../route-metadata";

const REVIEW_INSTANT = new Date("2026-08-30T12:00:00+01:00");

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

const DIGEST = "a".repeat(64);

const approvedThirdPartyDocument: LegalDocument = {
  slug: "third-party-notices",
  routeId: "legal-third-party-notices",
  title: "Third-party notices",
  sourcePath: "content/legal/third-party-notices.synthetic-approved.md",
  status: "approved",
  version: "1.0-synthetic",
  effectiveDate: "2026-08-29",
  lastReviewedDate: "2026-08-29",
  nextReviewDate: "2027-08-29",
  qualifiedApprover: {
    name: "Synthetic Reviewer",
    role: "Synthetic software-licensing reviewer",
    qualification: "Test fixture only",
    approvedAt: "2026-08-29",
  },
  approvalRequirement: "Synthetic fixture has no publication authority.",
};

const approvedThirdPartyPublication: Extract<ThirdPartyNoticePublication, { status: "approved" }> =
  {
    status: "approved",
    routeId: "legal-third-party-notices",
    legalDocument: approvedThirdPartyDocument,
    body: {
      slug: "third-party-notices",
      routeId: "legal-third-party-notices",
      version: approvedThirdPartyDocument.version,
      status: "approved",
      sourcePath: approvedThirdPartyDocument.sourcePath,
      sourceSha256: DIGEST,
      inventoryId: "synthetic-inventory",
      inventorySha256: DIGEST,
      releaseId: "synthetic-release",
      sections: [
        {
          id: "scope",
          heading: "Scope",
          body: ["Synthetic approved body for presentation testing only."],
        },
      ],
      privacyCrossReference: null,
    },
    publicationIdentity: {
      inventoryId: "synthetic-inventory",
      inventorySha256: DIGEST,
      releaseId: "synthetic-release",
      generatedAt: "2026-08-29T12:00:00+01:00",
      applications: [
        {
          applicationId: "synthetic-website",
          displayName: "IPXEase website",
          version: "1.0-synthetic",
          buildVersion: null,
        },
      ],
    },
    components: [
      {
        id: "synthetic-component",
        ecosystem: "npm",
        purl: "pkg:npm/synthetic-component@1.2.3",
        packageName: "Synthetic component",
        version: "1.2.3",
        distributionScopes: ["website-deployment-runtime"],
        licenceExpression: "MIT",
        copyrightOrNotice: "Copyright 2026 Synthetic Author",
        references: [
          {
            id: "synthetic-component-notice",
            kind: "notice",
            label: "Synthetic component notice",
            href: "/legal/third-party-notices#synthetic-component-notice",
            sha256: DIGEST,
            reviewStatus: "reviewed",
          },
        ],
      },
    ],
    privacyCrossReference: null,
  };

describe("trust, support, and legal components", () => {
  it("renders the route shell with and without an evidence status", () => {
    const { rerender } = render(
      <TrustPageShell eyebrow="Trust boundary" intro="Current evidence only." title="Security">
        <p>Route content</p>
      </TrustPageShell>,
    );

    expect(screen.getByRole("main")).toHaveAttribute("id", "main-content");
    expect(screen.getByRole("main")).toHaveAttribute("tabindex", "-1");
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
    expect(screen.getByText(/Reviewed 30 August 2026/u)).toBeVisible();
    expect(screen.queryByText(verified[0]!.id)).not.toBeInTheDocument();

    rerender(
      <EvidenceLedger
        availability="unavailable"
        claims={[withNativeVersion, withoutNativeVersion]}
      />,
    );
    expect(screen.getAllByText("Not qualified")).toHaveLength(2);
    expect(screen.getByText(new RegExp(withNativeVersion.nativeVersion ?? "", "u"))).toBeVisible();
  });

  it("keeps the bounded evidence register available through native progressive disclosure", () => {
    const verified = selectVerifiedClaimsForRoute("security", REVIEW_INSTANT);
    const { container } = render(
      <EvidenceFolio
        availability="available"
        claims={[verified[0]!]}
        summary="Review one current claim record"
      />,
    );

    const disclosure = container.querySelector("details");
    const summary = screen.getByText("Review one current claim record");
    expect(disclosure).not.toHaveAttribute("open");
    fireEvent.click(summary);
    expect(disclosure).toHaveAttribute("open");
    expect(screen.getByText("Verified")).toBeVisible();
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

    const rows = screen.getAllByRole("listitem");
    expect(within(rows[0]!).getByText(support.label)).toBeVisible();
    expect(within(rows[0]!).getByText(support.purpose)).toBeVisible();
    expect(within(rows[0]!).getByRole("link")).toHaveAttribute("href", support.path);
    expect(within(rows[1]!).getByText("Activation help")).toBeVisible();
    expect(within(rows[1]!).getByRole("link", { name: "Review activation help" })).toHaveAttribute(
      "href",
      licensing.path,
    );
  });

  it("renders a labelled white boundary dossier inside an authored technical scene", () => {
    const { rerender } = render(
      <TrustSection
        id="boundary"
        kicker="Authority"
        purpose="authority"
        title="Local authority"
        tone="near-black"
      >
        <SecurityBoundaryFigure
          boundaries={["The router allocates address leases.", "Listeners require an operator."]}
          reviewedAt="2026-08-30T12:00:00+01:00"
        />
      </TrustSection>,
    );

    expect(screen.getByRole("region", { name: "Local authority" })).toHaveAttribute(
      "data-tone",
      "near-black",
    );
    expect(screen.getByRole("region", { name: "Local authority" })).toHaveAttribute(
      "data-surface",
      "near-black",
    );
    expect(screen.getByRole("figure", { name: /Current public boundary model/iu })).toHaveAttribute(
      "data-theme",
      "light",
    );
    expect(screen.getByText("Conceptual boundary model")).toBeVisible();
    expect(screen.getByText("Claims reviewed 30 August 2026")).toBeVisible();
    expect(screen.getByText(/not a certification, compatibility matrix/iu)).toBeVisible();

    rerender(
      <TrustSection
        id="recovery"
        kicker="Recovery"
        purpose="operation"
        title="Account recovery"
        tone="page"
      >
        <p>Use the account boundary.</p>
      </TrustSection>,
    );
    expect(screen.getByRole("region", { name: "Account recovery" })).toHaveAttribute(
      "data-surface",
      "page",
    );
    expect(screen.getByRole("region", { name: "Account recovery" })).toHaveAttribute(
      "data-tone",
      "atmosphere",
    );
    expect(screen.getByRole("region", { name: "Account recovery" })).not.toHaveAttribute(
      "data-theme",
    );
  });

  it("renders each blocked legal gate without exposing draft body copy", () => {
    const draft = getLegalDocument("privacy");
    const { container, rerender } = render(
      <LegalDocumentView approvedDocument={null} document={draft}>
        <p>Draft body must remain hidden</p>
      </LegalDocumentView>,
    );

    expect(screen.getByText(/no current named qualified approval/iu)).toBeVisible();
    expect(screen.getAllByText("Not approved")).toHaveLength(2);
    expect(screen.queryByText("Draft body must remain hidden")).not.toBeInTheDocument();
    expect(container.querySelector("dl")).not.toBeNull();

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

  it("renders an approved Third-party Notices publication without exposing private bindings", () => {
    const { container } = render(
      <ThirdPartyNoticesView
        document={approvedThirdPartyDocument}
        publication={approvedThirdPartyPublication}
      />,
    );

    expect(screen.getByRole("navigation", { name: "On this page" })).toBeVisible();
    expect(screen.getByRole("link", { name: "Scope" })).toHaveAttribute("href", "#scope");
    expect(screen.getByRole("link", { name: "Component register" })).toHaveAttribute(
      "href",
      "#component-register",
    );
    expect(screen.getByRole("heading", { name: "Scope" })).toBeVisible();
    expect(screen.getByText("Synthetic component")).toBeVisible();

    const disclosure = container.querySelector("details");
    const summary = container.querySelector("summary");
    expect(disclosure).not.toBeNull();
    expect(summary).not.toBeNull();
    if (!disclosure || !summary) throw new Error("Expected a native component disclosure");
    expect(disclosure).not.toHaveAttribute("open");
    fireEvent.click(summary);
    expect(disclosure).toHaveAttribute("open");

    expect(screen.getByText("MIT")).toBeVisible();
    expect(screen.getByText("Website runtime")).toBeVisible();
    expect(screen.getByRole("link", { name: "Synthetic component notice" })).toHaveAttribute(
      "href",
      "/legal/third-party-notices#synthetic-component-notice",
    );
    expect(screen.queryByRole("link", { name: /privacy/iu })).not.toBeInTheDocument();
    expect(container).not.toHaveTextContent(/objectKey|signedUrl|grantToken|sessionToken/iu);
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
