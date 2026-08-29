import "server-only";

import type { ReleaseId } from "@/contracts/releases";

import { validateReleaseManifest } from "../domain/manifest-validation";
import type { ReleaseCatalogueSnapshot } from "../domain/release-selection";
import {
  canonicalCatalogueMatchesReleaseSnapshot,
  canonicalReleaseMatchesInternal,
  type CanonicalCurrentReleaseInput,
} from "../integrations/canonical-release-catalogue";
import { validateCanonicalReleaseManifest } from "../integrations/canonical-release-validation";
import {
  verifyCanonicalReleasePublicationContent,
  verifyCanonicalReleaseStateNotice,
} from "../integrations/release-content";
import type { ReleaseRuntime } from "./release-runtime";

const UUID =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/u;

function isReleaseId(value: string): value is ReleaseId {
  return UUID.test(value);
}

/** Reads W05 once, adapts that exact value, then proves the projection binding. */
export async function getVerifiedReleaseCatalogue(
  runtime: ReleaseRuntime,
): Promise<ReleaseCatalogueSnapshot> {
  const canonical = await runtime.persistence.catalogue.getCurrent("stable");
  const input: CanonicalCurrentReleaseInput =
    canonical === undefined
      ? Object.freeze({ state: "prelaunch" })
      : Object.freeze({ state: "current", catalogue: canonical });
  const snapshot = await runtime.adaptReleaseCatalogue(input);
  if (!canonicalCatalogueMatchesReleaseSnapshot(input, snapshot)) {
    throw new Error("Release catalogue projection failed canonical validation");
  }
  const contentCheckedAt = runtime.now();
  for (const candidate of snapshot.manifests) {
    const validated = validateReleaseManifest(candidate);
    if (
      !validated.valid ||
      validated.manifest.state === "draft" ||
      validated.manifest.state === "candidate"
    ) {
      continue;
    }
    if (validated.manifest.releaseId !== canonical?.release.id) {
      if (!isReleaseId(validated.manifest.releaseId)) {
        throw new Error(
          "Published release projection has no canonical identity",
        );
      }
      // oxlint-disable-next-line no-await-in-loop -- Each historical identity is verified before its content projection.
      const canonicalRelease = await runtime.persistence.releases.getById(
        validated.manifest.releaseId,
      );
      if (
        canonicalRelease === undefined ||
        !validateCanonicalReleaseManifest(canonicalRelease).valid ||
        !canonicalReleaseMatchesInternal(canonicalRelease, validated.manifest)
      ) {
        throw new Error(
          "Published release projection failed canonical binding",
        );
      }
    }
    if (
      verifyCanonicalReleasePublicationContent(
        validated.manifest,
        contentCheckedAt,
      ) !== "verified"
    ) {
      throw new Error("Published release content is not approved");
    }
    if (
      validated.manifest.state === "paused" ||
      validated.manifest.state === "recalled"
    ) {
      const notice =
        validated.manifest.state === "paused"
          ? validated.manifest.pause
          : validated.manifest.recall;
      if (
        notice === undefined ||
        verifyCanonicalReleaseStateNotice(
          {
            releaseId: validated.manifest.releaseId,
            state: validated.manifest.state,
            noticeId: notice.noticeId,
            reasonCode: notice.reasonCode,
            effectiveAt: notice.changedAt,
          },
          contentCheckedAt,
        ).state !== "verified"
      ) {
        throw new Error("Published release notice is not approved");
      }
    }
  }
  return snapshot;
}
