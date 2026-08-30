import { z } from "zod";

import { listApprovedLegalDocuments } from "./legal";
import { listReleaseNotes, type ReleaseNoteEntry } from "./releases";
import { DOCUMENTED_PUBLIC_ROUTE_IDS, routeIdSchema, type RouteId } from "./route-ids";
import { getRouteByPath, routeRecords } from "./routes";
import { httpsUrlSchema, nonEmptyStringSchema, publicPathSchema } from "./schema";

export const canonicalOrigin = "https://pxease.com" as const;

const publicMetadataSourceSchema = z.strictObject({
  title: nonEmptyStringSchema,
  description: z.string().trim().min(50).max(170),
});

const publicMetadataSources = z
  .record(z.enum(DOCUMENTED_PUBLIC_ROUTE_IDS), publicMetadataSourceSchema)
  .parse({
    home: {
      title: "IPXEase | Windows + Linux network boot from macOS",
      description:
        "Turn a Mac into a network-boot control room for prepared Windows and Linux media, explicit service control, x86 PC evidence and router-owned DHCP leases.",
    },
    product: {
      title: "IPXEase product | The whole boot path, from one Mac",
      description:
        "Explore IPXEase boot profiles, signed recipe packs, protected Windows delivery, exact QEMU UEFI qualifications and current open boundaries.",
    },
    workflow: {
      title: "IPXEase workflow | Source media to reconciled session",
      description:
        "Follow source classification, managed preparation, preflight, explicit Start, x86 client evidence, Stop, cleanup and reconciliation in IPXEase.",
    },
    pricing: {
      title: "IPXEase pricing | Trial, Personal, Pro and Business",
      description:
        "Compare the owner-approved IPXEase launch prices and exact rights. Checkout is disabled while catalogue, legal and release gates remain open.",
    },
    business: {
      title: "IPXEase Business | Planned organisation licensing",
      description:
        "Review the planned IPXEase Business base, organisation ownership, activation transfers, procurement and offline-licensing boundaries.",
    },
    download: {
      title: "Download IPXEase | Release status",
      description:
        "Review IPXEase prelaunch status, the private Build 97 binary identity, exact retained QEMU UEFI client evidence and open public-release gates.",
    },
    "release-notes": {
      title: "IPXEase release notes",
      description:
        "Read approved IPXEase release changes, native evidence and known limitations when public versions become available.",
    },
    "release-note": {
      title: "IPXEase release note",
      description:
        "Read the reviewed changes, release evidence, requirements and known limitations for one approved IPXEase version.",
    },
    security: {
      title: "IPXEase security | Trust and release evidence",
      description:
        "Review IPXEase network authority, explicit service control, fail-closed paths, release-signing status and the safe reporting route.",
    },
    support: {
      title: "IPXEase support",
      description:
        "Find IPXEase licensing, account, release and contact guidance without exposing licence keys, credentials or user-media contents.",
    },
    "support-licensing": {
      title: "IPXEase licensing help",
      description:
        "Understand the planned IPXEase trial, activation, device, expiry and recovery boundaries. Public licensing is not live yet.",
    },
    "support-contact": {
      title: "Contact IPXEase support",
      description:
        "Prepare a bounded IPXEase support request and learn which details are safe to share. Request delivery is not configured yet.",
    },
    "legal-privacy": {
      title: "IPXEase privacy notice",
      description:
        "Read the versioned IPXEase privacy notice after it receives qualified approval. The current source remains an unpublished draft.",
    },
    "legal-terms": {
      title: "IPXEase terms",
      description:
        "Read the versioned IPXEase website and product terms after qualified approval. The current source remains an unpublished draft.",
    },
    "legal-eula": {
      title: "IPXEase end-user licence agreement",
      description:
        "Read the versioned IPXEase end-user licence agreement after qualified approval. The current source remains an unpublished draft.",
    },
    "legal-refunds": {
      title: "IPXEase trial, cancellation and refunds",
      description:
        "Read approved IPXEase trial, cancellation and refund terms when qualified review is complete. The current source remains a draft.",
    },
    "legal-third-party-notices": {
      title: "IPXEase third-party notices",
      description:
        "Read exact, version-bound IPXEase third-party notices only after a generated inventory and sealed release receive qualified legal approval.",
    },
  });

const publicMetadataByRouteId = new Map(Object.entries(publicMetadataSources));

export const routeMetadataSchema = z.strictObject({
  routeId: routeIdSchema,
  title: nonEmptyStringSchema,
  description: nonEmptyStringSchema,
  canonical: httpsUrlSchema.nullable(),
  canonicalTemplate: nonEmptyStringSchema.nullable(),
  robots: z.strictObject({
    index: z.boolean(),
    follow: z.boolean(),
  }),
  openGraph: z.strictObject({
    title: nonEmptyStringSchema,
    description: nonEmptyStringSchema,
    type: z.enum(["website", "article"]),
    image: z.null(),
  }),
});

export type RouteMetadataSource = z.infer<typeof routeMetadataSchema>;

function publicCanonical(routeId: RouteId, path: string): string | null {
  if (routeId === "release-note") return null;
  return `${canonicalOrigin}${path}`;
}

export const routeMetadataSources = z.array(routeMetadataSchema).parse(
  routeRecords.map((route) => {
    const publicSource =
      route.family === "public" ? (publicMetadataByRouteId.get(route.id) ?? null) : null;
    const title = publicSource
      ? publicSource.title
      : route.family === "account"
        ? `${route.label} | IPXEase Account`
        : route.family === "auth"
          ? `${route.label} | IPXEase sign-in`
          : `${route.label} | IPXEase`;
    const description = publicSource?.description ?? route.purpose;
    const isLegalDraft = route.id.startsWith("legal-");
    const index = route.indexPolicy === "index" && !isLegalDraft;

    return {
      routeId: route.id,
      title,
      description,
      canonical: route.family === "public" ? publicCanonical(route.id, route.path) : null,
      canonicalTemplate:
        route.id === "release-note" ? `${canonicalOrigin}/release-notes/{version}` : null,
      robots: { index, follow: index },
      openGraph: {
        title,
        description,
        type: route.id === "release-note" ? "article" : "website",
        image: null,
      },
    };
  }),
);

const metadataByRouteId = new Map(
  routeMetadataSources.map((metadata) => [metadata.routeId, metadata]),
);

export function getRouteMetadata(routeReference: RouteId | `/${string}`): RouteMetadataSource {
  const routeId = routeReference.startsWith("/")
    ? getRouteByPath(routeReference).id
    : routeIdSchema.parse(routeReference);
  const metadata = metadataByRouteId.get(routeId);
  if (!metadata) throw new Error(`Missing metadata for route ${routeId}`);
  return metadata;
}

export function getReleaseNoteMetadata(entry: ReleaseNoteEntry): RouteMetadataSource {
  const approved = entry.status === "approved";
  return routeMetadataSchema.parse({
    routeId: "release-note",
    title: entry.seo.title,
    description: entry.seo.description,
    canonical: approved ? `${canonicalOrigin}/release-notes/${entry.slug}` : null,
    canonicalTemplate: null,
    robots: {
      index: approved && entry.seo.index,
      follow: approved && entry.seo.index,
    },
    openGraph: {
      title: entry.seo.title,
      description: entry.seo.description,
      type: "article",
      image: null,
    },
  });
}

export const openGraphImagePolicy = z
  .strictObject({
    publishDefaultImage: z.literal(false),
    reviewedAssetPath: z.null(),
    alt: z.null(),
    reason: nonEmptyStringSchema,
  })
  .parse({
    publishDefaultImage: false,
    reviewedAssetPath: null,
    alt: null,
    reason: "No reviewed social-card asset exists in the P0 baseline.",
  });

export const robotsSource = z
  .strictObject({
    userAgent: z.literal("*"),
    allow: z.array(publicPathSchema),
    disallow: z.array(publicPathSchema),
    sitemap: httpsUrlSchema,
    host: httpsUrlSchema,
  })
  .parse({
    userAgent: "*",
    allow: ["/"],
    disallow: [
      "/account",
      "/api",
      "/login",
      "/register",
      "/verify-email",
      "/forgot-password",
      "/reset-password",
      "/two-factor",
      "/recovery-code",
      "/passkey",
      "/oauth",
      "/session-expired",
      "/access-denied",
    ],
    sitemap: `${canonicalOrigin}/sitemap.xml`,
    host: canonicalOrigin,
  });

export type SitemapEntry = {
  url: string;
  lastModified: string;
};

export function buildSitemapEntries(at: Date = new Date()): SitemapEntry[] {
  const lastModified = "2026-08-29";
  const approvedLegalRouteIds = new Set(
    listApprovedLegalDocuments(at).map((document) => document.routeId),
  );
  const staticEntries = routeRecords
    .filter((route) => {
      if (route.family !== "public" || route.id === "release-note") return false;
      if (route.id.startsWith("legal-")) return approvedLegalRouteIds.has(route.id);
      return getRouteMetadata(route.id).robots.index;
    })
    .map((route) => ({ url: `${canonicalOrigin}${route.path}`, lastModified }));
  const releaseEntries = listReleaseNotes().map((entry) => ({
    url: `${canonicalOrigin}/release-notes/${entry.slug}`,
    lastModified: entry.releaseDate ?? lastModified,
  }));
  return [...staticEntries, ...releaseEntries];
}

export const websiteJsonLd = z
  .strictObject({
    "@context": z.literal("https://schema.org"),
    "@type": z.literal("WebSite"),
    name: z.literal("IPXEase"),
    url: httpsUrlSchema,
    description: nonEmptyStringSchema,
  })
  .parse({
    "@context": "https://schema.org",
    "@type": "WebSite",
    name: "IPXEase",
    url: canonicalOrigin,
    description:
      "IPXEase is a native Mac control room for prepared boot profiles, explicit service control and evidence-led Windows and Linux network boot.",
  });

export const structuredDataPolicy = z
  .strictObject({
    softwareApplication: z.literal(false),
    product: z.literal(false),
    offer: z.literal(false),
    aggregateRating: z.literal(false),
    review: z.literal(false),
    faqPage: z.literal(false),
    reviewedAt: z.literal("2026-08-29"),
    reason: nonEmptyStringSchema,
  })
  .parse({
    softwareApplication: false,
    product: false,
    offer: false,
    aggregateRating: false,
    review: false,
    faqPage: false,
    reviewedAt: "2026-08-29",
    reason:
      "IPXEase has no approved public release, live catalogue offer, rating or review. FAQ rich-result eligibility also does not apply. Publish WebSite data only.",
  });

if (metadataByRouteId.size !== routeRecords.length) {
  throw new Error("Metadata route coverage is incomplete or duplicated");
}
