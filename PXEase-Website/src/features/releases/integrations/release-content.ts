import "server-only";

import {
  ReleaseContentPublicationError,
  verifyReleasePublicationContent,
  verifyReleaseStateNotice,
  type ReleaseStateNoticeReference,
  type VerifiedReleaseStateNotice,
} from "@/content/releases";

import type { ReviewedReleaseContentVerifier } from "../application/release-publication";
import type { ReleaseManifest } from "../domain/release-manifest";

export type ReviewedContentDecision = "verified" | "missing" | "mismatch";

/** Maps the canonical W03 publication ledger to W18's fail-closed command gate. */
export function verifyCanonicalReleasePublicationContent(
  manifest: ReleaseManifest,
  at: Date,
): ReviewedContentDecision {
  try {
    verifyReleasePublicationContent(manifest, at);
    return "verified";
  } catch (error) {
    if (!(error instanceof ReleaseContentPublicationError)) throw error;
    return error.code === "release-note-not-found" ||
      error.code === "limitation-not-found"
      ? "missing"
      : "mismatch";
  }
}

export type ReviewedNoticeDecision =
  | Readonly<{
      state: "verified";
      value: VerifiedReleaseStateNotice;
    }>
  | Readonly<{ state: "missing" | "mismatch" }>;

/** Verifies exact reviewed W03 lifecycle copy, current claims and evidence. */
export function verifyCanonicalReleaseStateNotice(
  reference: ReleaseStateNoticeReference,
  at: Date,
): ReviewedNoticeDecision {
  try {
    return Object.freeze({
      state: "verified",
      value: verifyReleaseStateNotice(reference, at),
    });
  } catch (error) {
    if (!(error instanceof ReleaseContentPublicationError)) throw error;
    return Object.freeze({
      state: error.code === "release-notice-not-found" ? "missing" : "mismatch",
    });
  }
}

export const canonicalReviewedReleaseContentVerifier =
  Object.freeze<ReviewedReleaseContentVerifier>({
    verify: async (manifest: ReleaseManifest) =>
      verifyCanonicalReleasePublicationContent(
        manifest,
        new Date(manifest.updatedAt),
      ),
    verifyNotice: async (
      reference: ReleaseStateNoticeReference,
    ): Promise<ReviewedContentDecision> =>
      verifyCanonicalReleaseStateNotice(
        reference,
        new Date(reference.effectiveAt),
      ).state,
  });
