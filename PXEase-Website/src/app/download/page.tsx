import type { Metadata } from "next";

import {
  getCurrentReleasePresentation,
  getReviewedReleaseLimitation,
  releaseDownloadCopy,
  releaseSeoMetadata,
  verifyReleaseStateNotice,
} from "@/content/releases";
import { resolveRoutePath } from "@/content/routes";
import { canonicalOrigin } from "@/content/seo";
import { DownloadExperience } from "@/features/releases/components/release-pages";
import type { PublicReleaseDTO } from "@/features/releases/public/current-release";
import { getCurrentRelease } from "@/features/releases/public/get-current-release";

const DOWNLOAD_CANONICAL = new URL(
  releaseSeoMetadata.download.canonicalPath,
  canonicalOrigin,
).toString();

const BASE_METADATA: Metadata = {
  title: releaseSeoMetadata.download.title,
  description: releaseSeoMetadata.download.description,
  alternates: { canonical: DOWNLOAD_CANONICAL },
};

interface ReviewedNoticePresentation {
  readonly copy: Readonly<{
    eyebrow: string;
    heading: string;
    summary: string;
    detail: string;
    nextAction: string;
  }>;
}

export async function generateMetadata(): Promise<Metadata> {
  const release = await getCurrentRelease();
  if (release.state === "paused" || release.state === "recalled") {
    try {
      const reviewed = verifyReleaseStateNotice(release.notice).notice;
      return {
        title: reviewed.seo.title,
        description: reviewed.seo.description,
        alternates: { canonical: DOWNLOAD_CANONICAL },
        robots: { index: false, follow: false },
      };
    } catch {
      return {
        ...BASE_METADATA,
        robots: { index: false, follow: false },
      };
    }
  }
  return release.state === "degraded"
    ? { ...BASE_METADATA, robots: { index: false, follow: false } }
    : BASE_METADATA;
}

export default async function DownloadPage() {
  const presentation = getCurrentReleasePresentation();
  const resolvedRelease = await getCurrentRelease();
  let release: PublicReleaseDTO = resolvedRelease;
  let reviewedNotice: ReviewedNoticePresentation | undefined;
  if (resolvedRelease.state === "paused" || resolvedRelease.state === "recalled") {
    try {
      reviewedNotice = verifyReleaseStateNotice(resolvedRelease.notice).notice;
    } catch {
      release = Object.freeze({ state: "degraded" });
    }
  }
  const publishedRelease =
    release.state === "available" || release.state === "paused" || release.state === "recalled"
      ? release.release
      : null;
  const knownLimitationLabels =
    publishedRelease?.knownLimitationIds.flatMap((limitationId) => {
      const limitation = getReviewedReleaseLimitation(limitationId);
      return limitation === null ? [] : [limitation.copy];
    }) ?? [];
  return (
    <DownloadExperience
      release={release}
      copy={{
        ...releaseDownloadCopy,
        headline: presentation.headline,
        summary: presentation.summary,
        statusLabel: presentation.statusLabel,
        primaryCta: presentation.cta,
      }}
      primaryHref={resolveRoutePath(presentation.cta.routeId)}
      primaryEnabled={presentation.ctaEnabled}
      releaseNotesHref={resolveRoutePath(releaseDownloadCopy.secondaryRouteId)}
      {...(knownLimitationLabels.length === 0 ? {} : { knownLimitationLabels })}
      {...(reviewedNotice === undefined ? {} : { reviewedNotice })}
    />
  );
}
