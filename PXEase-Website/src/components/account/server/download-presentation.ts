import "server-only";

// cspell:words Faccount Fdownloads

import type {
  AccountDownloadDTO,
  AccountReleaseMetadata,
} from "@/features/releases/public/account-downloads";
import { createRequestId } from "@/lib/observability/request-id";

import type { AccountAccessState } from "../access-state";
import type { DownloadArtifactViewModel, DownloadsViewModel } from "../types";

export type DownloadsPageResult =
  | Readonly<{ state: "ready"; model: DownloadsViewModel }>
  | Readonly<{ state: "access"; access: AccountAccessState }>;

function supportedMacOS(release: AccountReleaseMetadata): string {
  return release.maximumMacOS
    ? `${release.minimumMacOS}–${release.maximumMacOS}`
    : `${release.minimumMacOS} or later`;
}

function toArtifact(release: AccountReleaseMetadata): DownloadArtifactViewModel {
  return {
    architectures: release.architectures,
    build: null,
    publishedAt: release.publishedAt,
    releaseId: release.releaseId,
    releaseNotesPath: release.releaseNotesHref,
    sha256: release.sha256,
    sizeBytes: release.sizeBytes,
    supportedMacOS: supportedMacOS(release),
    verificationLabel: "Approved release",
    version: release.version,
  };
}

function ineligibleReason(
  reason: Extract<AccountDownloadDTO, { state: "ineligible" }>["reason"],
): string {
  const reasons = {
    "access-denied": "This signed-in account cannot access the requested release.",
    "authentication-required": "Sign in again before checking download eligibility.",
    expired: "The current entitlement has expired and does not grant this download.",
    "no-entitlement": "This account does not currently have a download entitlement.",
    revoked: "The current entitlement has been revoked and cannot grant this download.",
  } as const;

  return reasons[reason];
}

/** W18 decides eligibility and release state; this mapper only supplies copy. */
export function toDownloadsViewModel(source: AccountDownloadDTO): DownloadsViewModel {
  switch (source.state) {
    case "available":
      return {
        artifacts: [toArtifact(source.release)],
        availability: "ready",
        problem: null,
        reason: "This approved release is eligible for the signed-in account.",
        releaseState: "available",
      };
    case "paused":
      return {
        artifacts: [],
        availability: "ready",
        problem: null,
        reason: "The current approved release is temporarily paused.",
        releaseState: "paused",
      };
    case "recalled":
      return {
        artifacts: [],
        availability: "ready",
        problem: null,
        reason: "The current release has been recalled and cannot be downloaded.",
        releaseState: "recalled",
      };
    case "no-compatible":
      return {
        artifacts: [],
        availability: "ready",
        problem: null,
        reason: "No approved release matches the requested Mac configuration.",
        releaseState: "no_compatible_release",
      };
    case "ineligible":
      return {
        artifacts: [],
        availability: "ready",
        problem: null,
        reason: ineligibleReason(source.reason),
        releaseState: "ineligible",
      };
    case "degraded":
      return {
        artifacts: [],
        availability: "degraded",
        problem: {
          detail:
            "Live entitlement and release state could not be checked. No download link was issued.",
          requestId: createRequestId(),
          retryable: true,
          title: "Downloads are temporarily unavailable",
        },
        reason:
          "Live entitlement and release state could not be checked, so no download link was issued.",
        releaseState: "degraded",
      };
    default:
      return unreachable(source);
  }
}

function unreachable(value: never): never {
  throw new Error(`Unsupported account download state: ${String(value)}`);
}

export function toDownloadsPageModel(source: AccountDownloadDTO): DownloadsPageResult {
  if (source.state === "ineligible") {
    if (source.reason === "authentication-required") {
      return {
        access: {
          kind: "session_expired",
          signInPath: "/login?returnTo=%2Faccount%2Fdownloads",
        },
        state: "access",
      };
    }

    if (source.reason === "access-denied") {
      return {
        access: { kind: "forbidden", requestId: createRequestId() },
        state: "access",
      };
    }
  }

  return { model: toDownloadsViewModel(source), state: "ready" };
}
