import {
  assertValidReleaseManifest,
  InvalidReleaseManifestError,
  validateReleaseManifest,
} from "./manifest-validation";
import type {
  ReleaseManifest,
  ReleaseState,
  ReleaseStateNotice,
} from "./release-manifest";

export const RELEASE_STATE_TRANSITIONS = Object.freeze({
  draft: Object.freeze(["candidate"] as const),
  candidate: Object.freeze(["draft", "available"] as const),
  available: Object.freeze(["paused", "recalled"] as const),
  paused: Object.freeze(["available", "recalled"] as const),
  recalled: Object.freeze([] as const),
} satisfies Readonly<Record<ReleaseState, readonly ReleaseState[]>>);

export interface ReleaseTransitionContext {
  readonly at: string;
  readonly notice?: Readonly<{
    noticeId: string;
    reasonCode: string;
  }>;
}

export type ReleaseTransitionErrorCode =
  | "invalid_manifest"
  | "invalid_transition"
  | "invalid_transition_time"
  | "notice_required"
  | "notice_not_allowed"
  | "publication_gate_failed";

export class ReleaseTransitionError extends Error {
  override readonly name = "ReleaseTransitionError";

  constructor(
    readonly code: ReleaseTransitionErrorCode,
    readonly from: ReleaseState,
    readonly to: ReleaseState,
    options: Readonly<{ cause?: unknown }> = {},
  ) {
    super("Release state transition was rejected", options);
  }
}

export function canTransitionRelease(
  from: ReleaseState,
  to: ReleaseState,
): boolean {
  return RELEASE_STATE_TRANSITIONS[from].some((candidate) => candidate === to);
}

function toNotice(
  context: ReleaseTransitionContext,
): ReleaseStateNotice | undefined {
  return context.notice === undefined
    ? undefined
    : Object.freeze({ ...context.notice, changedAt: context.at });
}

/**
 * Pure state transition. Persistence must still use an expected revision in one
 * transaction so a concurrent pause/recall cannot be overwritten.
 */
export function transitionRelease(
  input: ReleaseManifest,
  target: ReleaseState,
  context: ReleaseTransitionContext,
): ReleaseManifest {
  let current: ReleaseManifest;
  try {
    current = assertValidReleaseManifest(input);
  } catch (error) {
    throw new ReleaseTransitionError("invalid_manifest", input.state, target, {
      cause: error,
    });
  }

  if (!canTransitionRelease(current.state, target)) {
    throw new ReleaseTransitionError(
      "invalid_transition",
      current.state,
      target,
    );
  }
  if (
    !Number.isFinite(Date.parse(context.at)) ||
    Date.parse(context.at) < Date.parse(current.updatedAt)
  ) {
    throw new ReleaseTransitionError(
      "invalid_transition_time",
      current.state,
      target,
    );
  }

  const needsNotice = target === "paused" || target === "recalled";
  if (needsNotice && context.notice === undefined) {
    throw new ReleaseTransitionError("notice_required", current.state, target);
  }
  if (!needsNotice && context.notice !== undefined) {
    throw new ReleaseTransitionError(
      "notice_not_allowed",
      current.state,
      target,
    );
  }

  const notice = toNotice(context);
  const {
    pause: previousPause,
    recall: previousRecall,
    ...releaseWithoutNotices
  } = current;
  void previousPause;
  void previousRecall;
  const next: ReleaseManifest = Object.freeze({
    ...releaseWithoutNotices,
    revision: current.revision + 1,
    state: target,
    updatedAt: context.at,
    ...(target === "available" && current.publishedAt === undefined
      ? { publishedAt: context.at }
      : {}),
    ...(target === "paused" && notice !== undefined ? { pause: notice } : {}),
    ...(target === "recalled" && notice !== undefined
      ? { recall: notice }
      : {}),
  });

  const validation = validateReleaseManifest(next);
  if (!validation.valid) {
    const code: ReleaseTransitionErrorCode =
      target === "available" ? "publication_gate_failed" : "invalid_manifest";
    throw new ReleaseTransitionError(code, current.state, target, {
      cause: new InvalidReleaseManifestError(validation.issues),
    });
  }
  return validation.manifest;
}

export type CandidatePublicationDecision =
  | Readonly<{ publishable: true }>
  | Readonly<{
      publishable: false;
      reason: "not_candidate" | "future_publication" | "evidence_gate_failed";
      issues?: InvalidReleaseManifestError["issues"];
    }>;

export function evaluateCandidatePublication(
  candidate: ReleaseManifest,
  publicationTime: string,
  now: string,
): CandidatePublicationDecision {
  if (candidate.state !== "candidate")
    return Object.freeze({ publishable: false, reason: "not_candidate" });
  if (
    !Number.isFinite(Date.parse(publicationTime)) ||
    !Number.isFinite(Date.parse(now)) ||
    Date.parse(publicationTime) > Date.parse(now)
  ) {
    return Object.freeze({ publishable: false, reason: "future_publication" });
  }

  try {
    transitionRelease(candidate, "available", { at: publicationTime });
    return Object.freeze({ publishable: true });
  } catch (error) {
    if (
      error instanceof ReleaseTransitionError &&
      error.cause instanceof InvalidReleaseManifestError
    ) {
      return Object.freeze({
        publishable: false,
        reason: "evidence_gate_failed",
        issues: error.cause.issues,
      });
    }
    return Object.freeze({
      publishable: false,
      reason: "evidence_gate_failed",
    });
  }
}

export interface RollbackPlan {
  readonly releaseToDeactivate: ReleaseManifest;
  readonly releaseToRestore: ReleaseManifest;
  readonly newCurrentReleaseId: string;
}

/**
 * Produces both sides of a rollback for one atomic repository transaction.
 * A recalled predecessor is never revived.
 */
export function planReleaseRollback(
  current: ReleaseManifest,
  predecessor: ReleaseManifest,
  context: ReleaseTransitionContext &
    Readonly<{ disposition: "pause" | "recall" }>,
): RollbackPlan {
  assertValidReleaseManifest(current);
  assertValidReleaseManifest(predecessor);
  if (
    current.predecessorReleaseId !== predecessor.releaseId ||
    current.releaseId === predecessor.releaseId
  ) {
    throw new ReleaseTransitionError(
      "invalid_manifest",
      current.state,
      predecessor.state,
    );
  }
  if (
    current.state !== "available" ||
    (predecessor.state !== "available" && predecessor.state !== "paused")
  ) {
    throw new ReleaseTransitionError(
      "invalid_transition",
      current.state,
      predecessor.state,
    );
  }

  const releaseToDeactivate = transitionRelease(
    current,
    context.disposition === "recall" ? "recalled" : "paused",
    context,
  );
  const releaseToRestore =
    predecessor.state === "paused"
      ? transitionRelease(predecessor, "available", { at: context.at })
      : predecessor;

  return Object.freeze({
    releaseToDeactivate,
    releaseToRestore,
    newCurrentReleaseId: predecessor.releaseId,
  });
}
