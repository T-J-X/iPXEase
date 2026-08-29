import {
  validateReleaseManifest,
  type ManifestValidationIssue,
} from "./manifest-validation";
import type { MacArchitecture, ReleaseManifest } from "./release-manifest";

export interface ReleaseCatalogueSnapshot {
  readonly currentReleaseId: string | null;
  readonly manifests: readonly unknown[];
}

export type CurrentReleaseSelection =
  | Readonly<{ state: "prelaunch" }>
  | Readonly<{ state: "selected"; manifest: ReleaseManifest }>
  | Readonly<{
      state: "degraded";
      reason:
        | "invalid_manifest"
        | "missing_current_release"
        | "current_release_not_public";
      issues?: readonly ManifestValidationIssue[];
    }>;

export interface RequestedMacCompatibility {
  readonly architecture: MacArchitecture;
  readonly macOSVersion: string;
}

export type CompatibleReleaseSelection =
  | Readonly<{ state: "available"; manifest: ReleaseManifest }>
  | Readonly<{ state: "paused"; manifest: ReleaseManifest }>
  | Readonly<{ state: "recalled"; manifest: ReleaseManifest }>
  | Readonly<{ state: "no-compatible"; current: ReleaseManifest }>
  | Readonly<{ state: "prelaunch" }>
  | Readonly<{
      state: "degraded";
      reason:
        | "invalid_manifest"
        | "missing_current_release"
        | "current_release_not_public";
    }>;

export type ReleaseByIdSelection =
  | Readonly<{ state: "available"; manifest: ReleaseManifest }>
  | Readonly<{ state: "paused"; manifest: ReleaseManifest }>
  | Readonly<{ state: "recalled"; manifest: ReleaseManifest }>
  | Readonly<{ state: "unavailable" }>
  | Readonly<{
      state: "degraded";
      reason: "invalid_manifest";
      issues: readonly ManifestValidationIssue[];
    }>;

function compareNumericVersions(left: string, right: string): number {
  const leftParts = left.split(".").map(Number);
  const rightParts = right.split(".").map(Number);
  for (
    let index = 0;
    index < Math.max(leftParts.length, rightParts.length);
    index += 1
  ) {
    const difference = (leftParts[index] ?? 0) - (rightParts[index] ?? 0);
    if (difference !== 0) return difference;
  }
  return 0;
}

export function isReleaseCompatible(
  manifest: ReleaseManifest,
  requested: RequestedMacCompatibility,
): boolean {
  const validation = validateReleaseManifest(manifest);
  if (!validation.valid || manifest.state !== "available") return false;
  if (!manifest.artifact.architectures.includes(requested.architecture))
    return false;
  if (!/^\d+\.\d+\.\d+$/u.test(requested.macOSVersion)) return false;
  if (
    compareNumericVersions(
      requested.macOSVersion,
      manifest.compatibility.macOS.minimum,
    ) < 0
  )
    return false;
  const maximum = manifest.compatibility.macOS.maximum;
  return (
    maximum === undefined ||
    compareNumericVersions(requested.macOSVersion, maximum) <= 0
  );
}

/**
 * Resolves only the explicit, transactionally maintained current pointer. It
 * never guesses from a hidden URL, upload time, object listing or semver order.
 */
export function selectCurrentPublicRelease(
  snapshot: ReleaseCatalogueSnapshot,
): CurrentReleaseSelection {
  if (snapshot.currentReleaseId === null) {
    const hasPublishedRows = snapshot.manifests.some((candidate) => {
      const result = validateReleaseManifest(candidate);
      return (
        result.valid &&
        ["available", "paused", "recalled"].includes(result.manifest.state)
      );
    });
    return hasPublishedRows
      ? Object.freeze({ state: "degraded", reason: "missing_current_release" })
      : Object.freeze({ state: "prelaunch" });
  }

  const rawCurrent = snapshot.manifests.find((candidate) => {
    return (
      typeof candidate === "object" &&
      candidate !== null &&
      "releaseId" in candidate &&
      candidate.releaseId === snapshot.currentReleaseId
    );
  });
  if (rawCurrent === undefined)
    return Object.freeze({
      state: "degraded",
      reason: "missing_current_release",
    });

  const validation = validateReleaseManifest(rawCurrent);
  if (!validation.valid) {
    return Object.freeze({
      state: "degraded",
      reason: "invalid_manifest",
      issues: validation.issues,
    });
  }
  if (
    validation.manifest.state === "draft" ||
    validation.manifest.state === "candidate"
  ) {
    return Object.freeze({
      state: "degraded",
      reason: "current_release_not_public",
    });
  }
  return Object.freeze({ state: "selected", manifest: validation.manifest });
}

export function selectCurrentCompatibleRelease(
  snapshot: ReleaseCatalogueSnapshot,
  requested: RequestedMacCompatibility,
): CompatibleReleaseSelection {
  const current = selectCurrentPublicRelease(snapshot);
  if (current.state === "prelaunch") return current;
  if (current.state === "degraded")
    return Object.freeze({ state: "degraded", reason: current.reason });
  if (current.manifest.state === "paused")
    return Object.freeze({ state: "paused", manifest: current.manifest });
  if (current.manifest.state === "recalled")
    return Object.freeze({ state: "recalled", manifest: current.manifest });

  const currentPublishedAt = Date.parse(current.manifest.publishedAt ?? "");
  const compatible = snapshot.manifests.flatMap((candidate) => {
    const validation = validateReleaseManifest(candidate);
    if (!validation.valid) return [];
    const manifest = validation.manifest;
    if (
      manifest.channel !== current.manifest.channel ||
      manifest.state !== "available" ||
      Date.parse(manifest.publishedAt ?? "") > currentPublishedAt ||
      !isReleaseCompatible(manifest, requested)
    ) {
      return [];
    }
    return [manifest];
  });

  compatible.sort((left, right) => {
    const publicationDifference =
      Date.parse(right.publishedAt ?? "") - Date.parse(left.publishedAt ?? "");
    return publicationDifference !== 0
      ? publicationDifference
      : compareNumericVersions(
          right.version.split("-")[0] ?? right.version,
          left.version.split("-")[0] ?? left.version,
        );
  });

  const selected = compatible[0];
  return selected === undefined
    ? Object.freeze({ state: "no-compatible", current: current.manifest })
    : Object.freeze({ state: "available", manifest: selected });
}

/** Looks up an opaque server-owned release ID without exposing draft/candidate existence. */
export function selectPublicReleaseById(
  snapshot: ReleaseCatalogueSnapshot,
  releaseId: string,
): ReleaseByIdSelection {
  const candidate = snapshot.manifests.find(
    (value) =>
      typeof value === "object" &&
      value !== null &&
      "releaseId" in value &&
      value.releaseId === releaseId,
  );
  if (candidate === undefined) return Object.freeze({ state: "unavailable" });
  const validation = validateReleaseManifest(candidate);
  if (!validation.valid) {
    return Object.freeze({
      state: "degraded",
      reason: "invalid_manifest",
      issues: validation.issues,
    });
  }
  if (
    validation.manifest.state === "draft" ||
    validation.manifest.state === "candidate"
  ) {
    return Object.freeze({ state: "unavailable" });
  }
  return Object.freeze({
    state: validation.manifest.state,
    manifest: validation.manifest,
  });
}
