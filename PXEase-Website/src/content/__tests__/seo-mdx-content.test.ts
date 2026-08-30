import { readFileSync } from "node:fs";
import { resolve } from "node:path";

import { describe, expect, it } from "vitest";

import { faqRecords, faqStructuredDataPolicy } from "../faq";
import { homePageContent } from "../home";
import { validateReleaseNoteMdx } from "../mdx";
import { productPage, workflowPage } from "../pages";
import { ROUTE_IDS } from "../route-ids";
import {
  buildSitemapEntries,
  getRouteMetadata,
  routeMetadataSources,
  structuredDataPolicy,
  websiteJsonLd,
} from "../seo";
import { findForbiddenCustomerClaims } from "../terminology";

describe("metadata and structured data", () => {
  it("assembles evidence-resolved product and workflow route documents", () => {
    expect(productPage.route.id).toBe("product");
    expect(workflowPage.route.id).toBe("workflow");
    expect(productPage.claims.length).toBeGreaterThan(0);
    expect(workflowPage.claims.length).toBeGreaterThan(0);
    for (const page of [productPage, workflowPage]) {
      const claimIds = page.claims.map((claim) => claim.id);
      expect(claimIds).toEqual(expect.arrayContaining(page.release.claimIds));
      expect(claimIds).toHaveLength(new Set(claimIds).size);
    }
    expect(productPage.structuredData).toMatchObject({
      enabled: false,
      items: [],
    });
    expect(productPage.content.featureTruth.map((feature) => feature.label)).toContain(
      "Protected SMB delivery",
    );
    expect(workflowPage.content.ledger.at(-1)?.title).toBe("Stop and reconcile");
    expect(workflowPage.media).toHaveLength(5);
  });

  it("covers every route and provides the canonical Home record", () => {
    expect(routeMetadataSources.map((record) => record.routeId)).toEqual([...ROUTE_IDS]);
    expect(getRouteMetadata("/")).toMatchObject({
      routeId: "home",
      title: "IPXEase | Windows + Linux network boot from macOS",
      canonical: "https://pxease.com/",
      robots: { index: true, follow: true },
    });
  });

  it("publishes no fabricated offer, rating, review, product or FAQ markup", () => {
    expect(structuredDataPolicy).toMatchObject({
      softwareApplication: false,
      product: false,
      offer: false,
      aggregateRating: false,
      review: false,
      faqPage: false,
    });
    expect(faqStructuredDataPolicy.enabled).toBe(false);
    expect(faqRecords.every((record) => !record.structuredDataEligible)).toBe(true);
    expect(JSON.stringify(websiteJsonLd)).not.toMatch(
      /AggregateRating|Review|Offer|SoftwareApplication|Product/,
    );
  });

  it("excludes auth, account, draft legal and draft release-note routes from sitemap", () => {
    const urls = buildSitemapEntries(new Date("2026-08-29T12:00:00+01:00")).map(
      (entry) => entry.url,
    );
    expect(urls).toContain("https://pxease.com/");
    expect(urls.some((url) => url.includes("/account"))).toBe(false);
    expect(urls.some((url) => url.includes("/login"))).toBe(false);
    expect(urls.some((url) => url.includes("/legal/"))).toBe(false);
    expect(urls.some((url) => url.includes("development-checkpoint"))).toBe(false);
  });

  it("keeps the Third-party Notices draft canonical but not indexed", () => {
    expect(getRouteMetadata("/legal/third-party-notices")).toMatchObject({
      routeId: "legal-third-party-notices",
      title: "IPXEase third-party notices",
      canonical: "https://pxease.com/legal/third-party-notices",
      robots: { index: false, follow: false },
    });
  });
});

describe("release-note MDX", () => {
  it("accepts the draft sample using only allowlisted components", () => {
    const source = readFileSync(
      resolve(process.cwd(), "content/release-notes/0.1.0-development-checkpoint.draft.mdx"),
      "utf8",
    );
    expect(validateReleaseNoteMdx(source)).toEqual({
      valid: true,
      components: ["ReleaseCallout", "EvidenceList", "KnownLimitations"],
    });
  });

  it("rejects executable or unapproved MDX", () => {
    expect(validateReleaseNoteMdx('import x from "x"\n<script>alert(1)</script>')).toMatchObject({
      valid: false,
    });
    expect(validateReleaseNoteMdx("<UnknownWidget />")).toEqual({
      valid: false,
      errors: ["MDX component UnknownWidget is not on the release-note allowlist"],
    });
    expect(validateReleaseNoteMdx("<ReleaseCallout title={process.env.SECRET} />")).toMatchObject({
      valid: false,
    });
  });
});

describe("customer terminology", () => {
  it("detects unsupported marketing language", () => {
    expect(findForbiddenCustomerClaims("One-click setup supports all clients")).toEqual(
      expect.arrayContaining([
        expect.objectContaining({ id: "one-click" }),
        expect.objectContaining({ id: "broad-support" }),
      ]),
    );
    expect(
      findForbiddenCustomerClaims(
        "The first GUI supports Intel Macs, all Windows and all Linux clients",
      ),
    ).toEqual(
      expect.arrayContaining([
        expect.objectContaining({ id: "novelty-first" }),
        expect.objectContaining({ id: "intel-host-inference" }),
        expect.objectContaining({ id: "blanket-windows" }),
        expect.objectContaining({ id: "blanket-linux" }),
      ]),
    );
  });

  it("keeps the approved hero free of novelty and blanket-support claims", () => {
    const heroSource = [
      homePageContent.hero.eyebrow,
      homePageContent.hero.headline,
      homePageContent.hero.summary,
      homePageContent.hero.supportingTruth,
      homePageContent.hero.releaseNotice,
    ].join(" ");

    expect(findForbiddenCustomerClaims(heroSource)).toEqual([]);
  });
});
