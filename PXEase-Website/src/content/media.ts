import { z } from "zod";

import { assertClaimReferencesExist, assertClaimsAllowedForRoute } from "./claims";
import { routeIdSchema } from "./route-ids";
import { getRouteByPath } from "./routes";
import { claimIdSchema, mediaIdSchema, nonEmptyStringSchema, repositoryPathSchema } from "./schema";

export const mediaKindSchema = z.enum(["product-preview", "verified-screenshot"]);
export const mediaReviewStatusSchema = z.enum(["placeholder", "reviewed", "expired"]);

export const productMediaSchema = z
  .strictObject({
    id: mediaIdSchema,
    chapterId: z.string().regex(/^chapter-[a-z0-9]+(?:-[a-z0-9]+)*$/),
    kind: mediaKindSchema,
    approvalScope: z.enum(["concept-only", "screenshot-and-caption"]),
    title: nonEmptyStringSchema,
    alt: nonEmptyStringSchema,
    caption: nonEmptyStringSchema,
    sourcePath: repositoryPathSchema.nullable(),
    nativeVersion: nonEmptyStringSchema.nullable(),
    uiGeneration: nonEmptyStringSchema,
    reviewStatus: mediaReviewStatusSchema,
    reviewedAt: z.iso.datetime({ offset: true }).nullable(),
    expiresAt: z.iso.datetime({ offset: true }).nullable(),
    claimIds: z.array(claimIdSchema).min(1),
    allowedRoutes: z.array(routeIdSchema).min(1),
  })
  .superRefine((item, context) => {
    if (item.kind === "product-preview" && item.approvalScope !== "concept-only") {
      context.addIssue({
        code: "custom",
        message: "Product previews can be approved only as labelled concepts",
        path: ["approvalScope"],
      });
    }
    if (item.kind === "verified-screenshot") {
      if (
        item.approvalScope !== "screenshot-and-caption" ||
        !item.sourcePath ||
        !item.nativeVersion ||
        item.reviewStatus !== "reviewed"
      ) {
        context.addIssue({
          code: "custom",
          message: "Verified screenshots require a source, native version and reviewed status",
        });
      }
    }
    if (item.reviewStatus === "reviewed" && (!item.reviewedAt || !item.expiresAt)) {
      context.addIssue({
        code: "custom",
        message: "Reviewed media requires review and expiry timestamps",
      });
    }
    if (item.reviewStatus !== "reviewed" && (item.reviewedAt || item.expiresAt)) {
      context.addIssue({
        code: "custom",
        message: "Unreviewed media cannot carry active review timestamps",
      });
    }
  });

export type ProductMedia = z.infer<typeof productMediaSchema>;

export const productMediaManifest = z.array(productMediaSchema).parse([
  {
    id: "media-control-room-preview",
    chapterId: "chapter-control-room",
    kind: "product-preview",
    approvalScope: "concept-only",
    title: "Control room product preview",
    alt: "Labelled IPXEase preview separating media readiness, publication and network evidence.",
    caption: "Product preview. Final native UI and exact states may change before release.",
    sourcePath: null,
    nativeVersion: null,
    uiGeneration: "website-preview-2026-08-29-a",
    reviewStatus: "reviewed",
    reviewedAt: "2026-08-29T12:00:00+01:00",
    expiresAt: "2026-09-29T23:59:59+01:00",
    claimIds: ["claim-state-separation", "claim-current-evidence-only"],
    allowedRoutes: ["home", "product"],
  },
  {
    id: "media-discover-preview",
    chapterId: "chapter-discover",
    kind: "product-preview",
    approvalScope: "concept-only",
    title: "Discover chapter preview",
    alt: "Labelled IPXEase preview showing observed media separately from admitted media.",
    caption: "Product preview. Discovery is evidence, not publication authority.",
    sourcePath: null,
    nativeVersion: null,
    uiGeneration: "website-preview-2026-08-29-a",
    reviewStatus: "reviewed",
    reviewedAt: "2026-08-29T12:00:00+01:00",
    expiresAt: "2026-09-29T23:59:59+01:00",
    claimIds: ["claim-discovery-is-not-admission"],
    allowedRoutes: ["product", "workflow"],
  },
  {
    id: "media-prepare-preview",
    chapterId: "chapter-prepare",
    kind: "product-preview",
    approvalScope: "concept-only",
    title: "Prepare chapter preview",
    alt: "Labelled IPXEase preview showing source media and managed prepared state.",
    caption: "Product preview. Prepared state is separate from user-owned source media.",
    sourcePath: null,
    nativeVersion: null,
    uiGeneration: "website-preview-2026-08-29-a",
    reviewStatus: "reviewed",
    reviewedAt: "2026-08-29T12:00:00+01:00",
    expiresAt: "2026-09-29T23:59:59+01:00",
    claimIds: ["claim-managed-preparation", "claim-user-media-preserved"],
    allowedRoutes: ["product", "workflow"],
  },
  {
    id: "media-publish-preview",
    chapterId: "chapter-publish",
    kind: "product-preview",
    approvalScope: "concept-only",
    title: "Publish chapter preview",
    alt: "Labelled IPXEase preview showing desired profiles and an immutable active menu generation.",
    caption: "Product preview. Desired configuration and active publication remain distinct.",
    sourcePath: null,
    nativeVersion: null,
    uiGeneration: "website-preview-2026-08-29-a",
    reviewStatus: "reviewed",
    reviewedAt: "2026-08-29T12:00:00+01:00",
    expiresAt: "2026-09-29T23:59:59+01:00",
    claimIds: ["claim-immutable-active-menu", "claim-state-separation"],
    allowedRoutes: ["product", "workflow"],
  },
  {
    id: "media-observe-preview",
    chapterId: "chapter-observe",
    kind: "product-preview",
    approvalScope: "concept-only",
    title: "Observe chapter preview",
    alt: "Labelled IPXEase preview showing current network observations with timestamps.",
    caption: "Product preview. Only current evidence may appear healthy or successful.",
    sourcePath: null,
    nativeVersion: null,
    uiGeneration: "website-preview-2026-08-29-a",
    reviewStatus: "reviewed",
    reviewedAt: "2026-08-29T12:00:00+01:00",
    expiresAt: "2026-09-29T23:59:59+01:00",
    claimIds: ["claim-current-evidence-only", "claim-proxydhcp-router-authority"],
    allowedRoutes: ["product", "workflow"],
  },
  {
    id: "media-diagnose-preview",
    chapterId: "chapter-diagnose-recover",
    kind: "product-preview",
    approvalScope: "concept-only",
    title: "Diagnose and recover chapter preview",
    alt: "Labelled IPXEase preview showing a blocked path, evidence and a bounded next action.",
    caption: "Product preview. An unqualified path stays blocked and names the next safe action.",
    sourcePath: null,
    nativeVersion: null,
    uiGeneration: "website-preview-2026-08-29-a",
    reviewStatus: "reviewed",
    reviewedAt: "2026-08-29T12:00:00+01:00",
    expiresAt: "2026-09-29T23:59:59+01:00",
    claimIds: ["claim-unqualified-paths-fail-closed", "claim-current-evidence-only"],
    allowedRoutes: ["product", "workflow"],
  },
]);

export const mediaPlacementSchema = z.strictObject({
  routeId: routeIdSchema,
  placement: z.string().regex(/^[a-z0-9]+(?:-[a-z0-9]+)*$/),
  mediaId: mediaIdSchema,
});

export const mediaPlacements = z.array(mediaPlacementSchema).parse([
  {
    routeId: "home",
    placement: "home-primary",
    mediaId: "media-control-room-preview",
  },
  {
    routeId: "product",
    placement: "product-primary",
    mediaId: "media-control-room-preview",
  },
  {
    routeId: "workflow",
    placement: "workflow-discover",
    mediaId: "media-discover-preview",
  },
  {
    routeId: "workflow",
    placement: "workflow-prepare",
    mediaId: "media-prepare-preview",
  },
  {
    routeId: "workflow",
    placement: "workflow-publish",
    mediaId: "media-publish-preview",
  },
  {
    routeId: "workflow",
    placement: "workflow-observe",
    mediaId: "media-observe-preview",
  },
  {
    routeId: "workflow",
    placement: "workflow-diagnose-recover",
    mediaId: "media-diagnose-preview",
  },
]);

const mediaById = new Map(productMediaManifest.map((item) => [item.id, item]));
const mediaByChapterId = new Map(productMediaManifest.map((item) => [item.chapterId, item]));

export function getProductMedia(mediaId: string): ProductMedia {
  const item = mediaById.get(mediaId);
  if (!item) throw new Error(`Unknown product media ${mediaId}`);
  return item;
}

export function getProductMediaByChapter(chapterId: string): ProductMedia {
  const item = mediaByChapterId.get(chapterId);
  if (!item) throw new Error(`Unknown product media chapter ${chapterId}`);
  return item;
}

export function listReviewedScreenshots(at: Date = new Date()): ProductMedia[] {
  return productMediaManifest.filter(
    (item) =>
      item.kind === "verified-screenshot" &&
      item.reviewStatus === "reviewed" &&
      item.expiresAt !== null &&
      Date.parse(item.expiresAt) > at.getTime(),
  );
}

export function getApprovedMediaForRoute(
  routePath: string,
  placement: string,
  at: Date = new Date(),
): ProductMedia | null {
  const route = getRouteByPath(routePath);
  const selectedPlacement = mediaPlacements.find(
    (candidate) => candidate.routeId === route.id && candidate.placement === placement,
  );
  if (!selectedPlacement) return null;
  const item = getProductMedia(selectedPlacement.mediaId);
  if (
    item.reviewStatus !== "reviewed" ||
    !item.reviewedAt ||
    !item.expiresAt ||
    (item.kind === "verified-screenshot" && !item.sourcePath) ||
    Date.parse(item.expiresAt) <= at.getTime()
  ) {
    return null;
  }
  return item;
}

export const mediaUnavailableContent = z
  .strictObject({
    label: nonEmptyStringSchema,
    body: nonEmptyStringSchema,
  })
  .parse({
    label: "Product media unavailable",
    body: "No current reviewed Product preview or verified screenshot is approved for this placement. Render the copy without inventing a product state.",
  });

export type MediaPresentation =
  | { status: "approved"; media: ProductMedia }
  | {
      status: "unavailable";
      media: null;
      content: typeof mediaUnavailableContent;
    };

export function getMediaPresentationForRoute(
  routePath: string,
  placement: string,
  at: Date = new Date(),
): MediaPresentation {
  const media = getApprovedMediaForRoute(routePath, placement, at);
  if (media) return { status: "approved", media };
  return {
    status: "unavailable",
    media: null,
    content: mediaUnavailableContent,
  };
}

for (const item of productMediaManifest) {
  assertClaimReferencesExist(item.claimIds);
  for (const routeId of item.allowedRoutes) {
    assertClaimsAllowedForRoute(item.claimIds, routeId);
  }
}
if (mediaById.size !== productMediaManifest.length) throw new Error("Duplicate media IDs");
if (mediaByChapterId.size !== productMediaManifest.length) {
  throw new Error("Duplicate product media chapter IDs");
}
for (const placement of mediaPlacements) {
  const media = mediaById.get(placement.mediaId);
  if (!media || !media.allowedRoutes.includes(placement.routeId)) {
    throw new Error(`Invalid media placement ${placement.placement}`);
  }
}
