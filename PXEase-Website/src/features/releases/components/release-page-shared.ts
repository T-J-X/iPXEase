import type { StatusState } from "@/components/ui/StatusLabel";
import type { ReleaseCta } from "@/content/releases";

import type { PublicReleaseDTO, PublicReleaseMetadata } from "../public/current-release";

export interface DownloadExperienceCopy {
  readonly eyebrow: string;
  readonly headline: string;
  readonly summary: string;
  readonly statusLabel: string;
  readonly requirementLabel: string;
  readonly limitationHeading: string;
  readonly limitationBody: string;
  readonly primaryCta: ReleaseCta;
}

export interface ReleaseStateNoticePresentation {
  readonly copy: Readonly<{
    eyebrow: string;
    heading: string;
    summary: string;
    detail: string;
    nextAction: string;
  }>;
}

const RELEASE_DATE_FORMATTER = new Intl.DateTimeFormat("en-GB", {
  dateStyle: "long",
  timeZone: "UTC",
});
const RELEASE_SIZE_FORMATTER = new Intl.NumberFormat("en-GB", {
  maximumFractionDigits: 1,
});

export function formatReleaseDate(value: string): string {
  return RELEASE_DATE_FORMATTER.format(new Date(value));
}

export function formatReleaseBytes(value: number): string {
  const units = ["bytes", "KB", "MB", "GB"] as const;
  let amount = value;
  let unitIndex = 0;
  while (amount >= 1_000 && unitIndex < units.length - 1) {
    amount /= 1_000;
    unitIndex += 1;
  }
  return `${RELEASE_SIZE_FORMATTER.format(amount)} ${units[unitIndex]}`;
}

export function formatSupportedMacOS(release: PublicReleaseMetadata): string {
  return release.maximumMacOS === undefined
    ? `${release.minimumMacOS} or later`
    : `${release.minimumMacOS}–${release.maximumMacOS}`;
}

export function releaseStatusState(state: PublicReleaseDTO["state"]): StatusState {
  if (state === "available") return "success";
  if (state === "recalled") return "danger";
  if (state === "paused" || state === "degraded") return "warning";
  return "neutral";
}

export function artifactRecordLabel(state: PublicReleaseDTO["state"]): string {
  if (state === "available") return "Approved artifact record";
  if (state === "paused") return "Paused artifact record";
  if (state === "recalled") return "Recalled artifact record";
  return "No public artifact record";
}
