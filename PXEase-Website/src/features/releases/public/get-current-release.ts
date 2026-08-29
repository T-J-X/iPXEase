import "server-only";

import {
  currentApprovedRelease,
  type ApprovedReleaseManifest,
} from "@/content/releases";

import {
  selectCurrentPublicRelease,
  type ReleaseCatalogueSnapshot,
} from "../domain/release-selection";
import { getReleaseRuntime } from "../server/release-runtime";
import { getVerifiedReleaseCatalogue } from "../server/verified-release-catalogue";
import {
  getCurrentPublicRelease,
  type PublicReleaseDTO,
} from "./current-release";

function compareStrings(left: string, right: string): number {
  if (left < right) return -1;
  if (left > right) return 1;
  return 0;
}

function matchesContentApproval(
  approved: ApprovedReleaseManifest,
  snapshot: ReleaseCatalogueSnapshot,
): boolean {
  const selected = selectCurrentPublicRelease(snapshot);
  if (selected.state !== "selected") return false;
  const manifest = selected.manifest;
  const actualArchitectures =
    manifest.artifact.architectures.toSorted(compareStrings);
  const approvedArchitectures = approved.architectures.toSorted(compareStrings);
  const actualLimitations =
    manifest.knownLimitationIds.toSorted(compareStrings);
  const approvedLimitations =
    approved.knownLimitationIds.toSorted(compareStrings);
  return (
    approved.version === manifest.version &&
    approved.buildVersion === manifest.buildVersion &&
    approved.state === manifest.state &&
    manifest.publishedAt?.startsWith(`${approved.publishedAt}T`) === true &&
    approved.compatibility.macOS.minimum ===
      manifest.compatibility.macOS.minimum &&
    approved.compatibility.macOS.maximum ===
      manifest.compatibility.macOS.maximum &&
    actualArchitectures.join(",") === approvedArchitectures.join(",") &&
    approved.artifactObjectVersionId === manifest.artifact.objectVersionId &&
    approved.artifactSizeBytes === manifest.artifact.sizeBytes &&
    approved.artifactSha256 === manifest.artifact.sha256 &&
    approved.artifactContentType === manifest.artifact.contentType &&
    approved.releaseNotesSlug === manifest.releaseNotesSlug &&
    actualLimitations.join(",") === approvedLimitations.join(",") &&
    manifest.eligibility.productKeys.length === 1 &&
    approved.minimumEntitlement === manifest.eligibility.productKeys[0] &&
    approved.rollbackPredecessor === (manifest.predecessorReleaseId ?? null) &&
    manifest.evidence !== undefined &&
    approved.appleTeamIdentity === manifest.evidence.signing.identity &&
    approved.notarisationEvidence ===
      manifest.evidence.notarization.reference.path &&
    approved.approvedBy === manifest.evidence.approval.releaseReviewerId &&
    manifest.evidence.approval.approvedAt.startsWith(
      `${approved.approvalDate}T`,
    )
  );
}

/** Configured public query. Content truth keeps the website prelaunch until W18 has an approved manifest. */
export async function getCurrentRelease(): Promise<PublicReleaseDTO> {
  if (currentApprovedRelease === null) {
    return Object.freeze({ state: "prelaunch" });
  }

  try {
    const runtime = await getReleaseRuntime();
    if (runtime === null) return Object.freeze({ state: "degraded" });
    const snapshot = await getVerifiedReleaseCatalogue(runtime);
    if (!matchesContentApproval(currentApprovedRelease, snapshot))
      return Object.freeze({ state: "degraded" });
    return getCurrentPublicRelease(snapshot);
  } catch {
    return Object.freeze({ state: "degraded" });
  }
}
