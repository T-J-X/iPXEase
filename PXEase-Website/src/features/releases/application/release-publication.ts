import "server-only";

import type {
  NativeEvidenceReference,
  ReleaseManifest,
} from "../domain/release-manifest";
import {
  planReleaseRollback,
  transitionRelease,
  type RollbackPlan,
} from "../domain/release-state-machine";
import {
  verifyStoredArtifactMetadata,
  verifyStoredArtifactRead,
} from "../storage/artifact-integrity";
import type { ReleaseArtifactAccess } from "../storage/release-artifact-access";

export const RELEASE_ADMIN_ACTIONS = [
  "publish",
  "pause",
  "recall",
  "rollback",
] as const;
export type ReleaseAdminAction = (typeof RELEASE_ADMIN_ACTIONS)[number];

export interface ReleaseCommandPrincipal {
  readonly kind: "admin" | "service";
  readonly actorId: string;
}

export interface ReleaseCommandAudit {
  readonly eventId: string;
  readonly requestId: string;
  readonly action: `release.${ReleaseAdminAction}`;
  readonly outcome: "succeeded" | "denied" | "failed";
  readonly reasonCode: string;
  readonly actor: ReleaseCommandPrincipal;
  readonly releaseId: string;
  readonly occurredAt: string;
}

export interface ReleaseCommandStore {
  getById(releaseId: string): Promise<ReleaseManifest | null>;
  commitTransition(
    input: Readonly<{
      expectedRevision: number;
      manifest: ReleaseManifest;
      setCurrentReleaseId?: string;
      revokeActiveDownloadGrants: boolean;
      audit: ReleaseCommandAudit;
    }>,
  ): Promise<"committed" | "conflict">;
  commitRollback(
    input: Readonly<{
      expectedCurrentReleaseId: string;
      expectedCurrentRevision: number;
      expectedPredecessorRevision: number;
      plan: RollbackPlan;
      revokeActiveDownloadGrantsForReleaseId: string;
      audit: ReleaseCommandAudit;
    }>,
  ): Promise<"committed" | "conflict">;
  appendAudit(audit: ReleaseCommandAudit): Promise<void>;
}

export interface RetainedNativeEvidenceVerifier {
  /** Read-only verification of a repository/retention reference and its exact digest. */
  verify(
    reference: NativeEvidenceReference,
  ): Promise<"verified" | "missing" | "digest_mismatch">;
}

export interface ReviewedReleaseContentVerifier {
  /** Verifies the exact approved W03 release-note slug and limitation IDs. */
  verify(
    manifest: ReleaseManifest,
  ): Promise<"verified" | "missing" | "mismatch">;
  /** Verifies reviewed pause/recall copy before exposing its identifier. */
  verifyNotice(
    notice: Readonly<{
      releaseId: string;
      state: "paused" | "recalled";
      noticeId: string;
      reasonCode: string;
      effectiveAt: string;
    }>,
  ): Promise<"verified" | "missing" | "mismatch">;
}

export interface ReleasePublicationDependencies {
  readonly store: ReleaseCommandStore;
  readonly artifactAccess: ReleaseArtifactAccess;
  readonly evidenceVerifier: RetainedNativeEvidenceVerifier;
  readonly contentVerifier: ReviewedReleaseContentVerifier;
  authorize(
    principal: ReleaseCommandPrincipal,
    action: ReleaseAdminAction,
  ): Promise<boolean>;
  now(): Date;
  generateAuditEventId(): string;
}

export interface ReleaseCommandInput {
  readonly principal: ReleaseCommandPrincipal;
  readonly requestId: string;
  readonly releaseId: string;
  readonly expectedRevision: number;
}

export type ReleaseCommandResult =
  | Readonly<{ ok: true; manifest: ReleaseManifest }>
  | Readonly<{
      ok: false;
      reason:
        | "access_denied"
        | "release_unavailable"
        | "conflict"
        | "invalid_transition"
        | "evidence_gate_failed"
        | "content_gate_failed"
        | "artifact_gate_failed"
        | "dependency_unavailable";
    }>;

const SAFE_ID = /^[A-Za-z0-9][A-Za-z0-9._:-]{0,199}$/u;

function validateCommandInput(input: ReleaseCommandInput): void {
  if (
    !SAFE_ID.test(input.requestId) ||
    !SAFE_ID.test(input.releaseId) ||
    !SAFE_ID.test(input.principal.actorId) ||
    !Number.isSafeInteger(input.expectedRevision) ||
    input.expectedRevision < 1
  ) {
    throw new Error("Release command input is invalid");
  }
}

function evidenceReferences(
  manifest: ReleaseManifest,
): readonly NativeEvidenceReference[] {
  const evidence = manifest.evidence;
  if (evidence === undefined) return Object.freeze([]);
  return Object.freeze([
    evidence.build.reference,
    evidence.architecture.reference,
    evidence.signing.reference,
    evidence.notarization.reference,
    evidence.gatekeeper.reference,
    evidence.sparkle.reference,
    evidence.installation.reference,
    evidence.malwareScan.reference,
  ]);
}

async function verifyRetainedEvidence(
  verifier: RetainedNativeEvidenceVerifier,
  manifest: ReleaseManifest,
): Promise<boolean> {
  const references = evidenceReferences(manifest);
  if (references.length !== 8) return false;
  const results = await Promise.all(
    references.map((reference) => verifier.verify(reference)),
  );
  return results.every((result) => result === "verified");
}

async function verifyArtifact(
  artifactAccess: ReleaseArtifactAccess,
  manifest: ReleaseManifest,
): Promise<boolean> {
  const address = {
    objectKey: manifest.artifact.objectKey,
    objectVersionId: manifest.artifact.objectVersionId,
  } as const;
  const metadata = await artifactAccess.head(address);
  if (!verifyStoredArtifactMetadata(manifest, metadata).valid) return false;

  const expectedRange = Object.freeze({ start: 0, end: 0 });
  const stored = await artifactAccess.read(address, expectedRange);
  if (!verifyStoredArtifactRead(manifest, stored, expectedRange).valid)
    return false;

  const reader = stored.body.getReader();
  let byteLength = 0;
  for (;;) {
    // oxlint-disable-next-line no-await-in-loop -- Stream chunks are sequential.
    const result = await reader.read();
    if (result.done) break;
    byteLength += result.value.byteLength;
    if (byteLength > 1) {
      // oxlint-disable-next-line no-await-in-loop -- Cancellation follows the read.
      await reader.cancel();
      return false;
    }
  }
  return byteLength === 1;
}

async function verifyReviewedNotice(
  verifier: ReviewedReleaseContentVerifier,
  manifest: ReleaseManifest,
): Promise<boolean> {
  if (manifest.state !== "paused" && manifest.state !== "recalled")
    return false;
  const notice = manifest.state === "paused" ? manifest.pause : manifest.recall;
  if (notice === undefined) return false;
  return (
    (await verifier.verifyNotice({
      releaseId: manifest.releaseId,
      state: manifest.state,
      noticeId: notice.noticeId,
      reasonCode: notice.reasonCode,
      effectiveAt: notice.changedAt,
    })) === "verified"
  );
}

function auditFor(
  dependencies: ReleasePublicationDependencies,
  input: ReleaseCommandInput,
  action: ReleaseAdminAction,
  outcome: ReleaseCommandAudit["outcome"],
  reasonCode: string,
  occurredAt: string,
): ReleaseCommandAudit {
  return Object.freeze({
    eventId: dependencies.generateAuditEventId(),
    requestId: input.requestId,
    action: `release.${action}`,
    outcome,
    reasonCode,
    actor: Object.freeze({ ...input.principal }),
    releaseId: input.releaseId,
    occurredAt,
  });
}

async function authorizeOrAudit(
  dependencies: ReleasePublicationDependencies,
  input: ReleaseCommandInput,
  action: ReleaseAdminAction,
  occurredAt: string,
): Promise<boolean> {
  if (await dependencies.authorize(input.principal, action)) return true;
  await dependencies.store.appendAudit(
    auditFor(
      dependencies,
      input,
      action,
      "denied",
      "access_denied",
      occurredAt,
    ),
  );
  return false;
}

async function appendFailure(
  dependencies: ReleasePublicationDependencies,
  input: ReleaseCommandInput,
  action: ReleaseAdminAction,
  reasonCode: Exclude<ReleaseCommandResult, { ok: true }>["reason"],
  occurredAt: string,
): Promise<ReleaseCommandResult> {
  await dependencies.store.appendAudit(
    auditFor(
      dependencies,
      input,
      action,
      reasonCode === "access_denied" ? "denied" : "failed",
      reasonCode,
      occurredAt,
    ),
  );
  return Object.freeze({ ok: false, reason: reasonCode });
}

export async function publishRelease(
  input: ReleaseCommandInput,
  dependencies: ReleasePublicationDependencies,
): Promise<ReleaseCommandResult> {
  validateCommandInput(input);
  const occurredAt = dependencies.now().toISOString();
  if (!(await authorizeOrAudit(dependencies, input, "publish", occurredAt))) {
    return Object.freeze({ ok: false, reason: "access_denied" });
  }

  let current: ReleaseManifest | null;
  try {
    current = await dependencies.store.getById(input.releaseId);
  } catch {
    return appendFailure(
      dependencies,
      input,
      "publish",
      "dependency_unavailable",
      occurredAt,
    );
  }
  if (current === null)
    return appendFailure(
      dependencies,
      input,
      "publish",
      "release_unavailable",
      occurredAt,
    );
  if (current.revision !== input.expectedRevision)
    return appendFailure(
      dependencies,
      input,
      "publish",
      "conflict",
      occurredAt,
    );

  let available: ReleaseManifest;
  try {
    available = transitionRelease(current, "available", { at: occurredAt });
  } catch {
    return appendFailure(
      dependencies,
      input,
      "publish",
      "evidence_gate_failed",
      occurredAt,
    );
  }
  try {
    if (
      !(await verifyRetainedEvidence(dependencies.evidenceVerifier, available))
    ) {
      return appendFailure(
        dependencies,
        input,
        "publish",
        "evidence_gate_failed",
        occurredAt,
      );
    }
    if ((await dependencies.contentVerifier.verify(available)) !== "verified") {
      return appendFailure(
        dependencies,
        input,
        "publish",
        "content_gate_failed",
        occurredAt,
      );
    }
    if (!(await verifyArtifact(dependencies.artifactAccess, available))) {
      return appendFailure(
        dependencies,
        input,
        "publish",
        "artifact_gate_failed",
        occurredAt,
      );
    }
  } catch {
    return appendFailure(
      dependencies,
      input,
      "publish",
      "dependency_unavailable",
      occurredAt,
    );
  }

  const committed = await dependencies.store.commitTransition({
    expectedRevision: input.expectedRevision,
    manifest: available,
    setCurrentReleaseId: available.releaseId,
    revokeActiveDownloadGrants: false,
    audit: auditFor(
      dependencies,
      input,
      "publish",
      "succeeded",
      "allowed",
      occurredAt,
    ),
  });
  return committed === "committed"
    ? Object.freeze({ ok: true, manifest: available })
    : appendFailure(dependencies, input, "publish", "conflict", occurredAt);
}

export async function pauseRelease(
  input: ReleaseCommandInput &
    Readonly<{ noticeId: string; reasonCode: string }>,
  dependencies: ReleasePublicationDependencies,
): Promise<ReleaseCommandResult> {
  return transitionPublicRelease(input, "pause", "paused", dependencies);
}

export async function recallRelease(
  input: ReleaseCommandInput &
    Readonly<{ noticeId: string; reasonCode: string }>,
  dependencies: ReleasePublicationDependencies,
): Promise<ReleaseCommandResult> {
  return transitionPublicRelease(input, "recall", "recalled", dependencies);
}

async function transitionPublicRelease(
  input: ReleaseCommandInput &
    Readonly<{ noticeId: string; reasonCode: string }>,
  action: "pause" | "recall",
  target: "paused" | "recalled",
  dependencies: ReleasePublicationDependencies,
): Promise<ReleaseCommandResult> {
  validateCommandInput(input);
  if (
    !SAFE_ID.test(input.noticeId) ||
    !/^[a-z][a-z0-9_.-]{0,95}$/u.test(input.reasonCode)
  ) {
    throw new Error("Release notice input is invalid");
  }
  const occurredAt = dependencies.now().toISOString();
  if (!(await authorizeOrAudit(dependencies, input, action, occurredAt))) {
    return Object.freeze({ ok: false, reason: "access_denied" });
  }
  let current: ReleaseManifest | null;
  try {
    current = await dependencies.store.getById(input.releaseId);
  } catch {
    return appendFailure(
      dependencies,
      input,
      action,
      "dependency_unavailable",
      occurredAt,
    );
  }
  if (current === null)
    return appendFailure(
      dependencies,
      input,
      action,
      "release_unavailable",
      occurredAt,
    );
  if (current.revision !== input.expectedRevision)
    return appendFailure(dependencies, input, action, "conflict", occurredAt);
  let next: ReleaseManifest;
  try {
    next = transitionRelease(current, target, {
      at: occurredAt,
      notice: { noticeId: input.noticeId, reasonCode: input.reasonCode },
    });
  } catch {
    return appendFailure(
      dependencies,
      input,
      action,
      "invalid_transition",
      occurredAt,
    );
  }
  try {
    if (!(await verifyReviewedNotice(dependencies.contentVerifier, next))) {
      return appendFailure(
        dependencies,
        input,
        action,
        "content_gate_failed",
        occurredAt,
      );
    }
  } catch {
    return appendFailure(
      dependencies,
      input,
      action,
      "dependency_unavailable",
      occurredAt,
    );
  }
  const committed = await dependencies.store.commitTransition({
    expectedRevision: input.expectedRevision,
    manifest: next,
    revokeActiveDownloadGrants: action === "recall",
    audit: auditFor(
      dependencies,
      input,
      action,
      "succeeded",
      "allowed",
      occurredAt,
    ),
  });
  return committed === "committed"
    ? Object.freeze({ ok: true, manifest: next })
    : appendFailure(dependencies, input, action, "conflict", occurredAt);
}

export async function rollbackRelease(
  input: ReleaseCommandInput &
    Readonly<{
      predecessorReleaseId: string;
      expectedPredecessorRevision: number;
      disposition: "pause" | "recall";
      noticeId: string;
      reasonCode: string;
    }>,
  dependencies: ReleasePublicationDependencies,
): Promise<ReleaseCommandResult> {
  validateCommandInput(input);
  if (
    !SAFE_ID.test(input.predecessorReleaseId) ||
    !Number.isSafeInteger(input.expectedPredecessorRevision) ||
    input.expectedPredecessorRevision < 1 ||
    !SAFE_ID.test(input.noticeId) ||
    !/^[a-z][a-z0-9_.-]{0,95}$/u.test(input.reasonCode)
  ) {
    throw new Error("Rollback input is invalid");
  }
  const occurredAt = dependencies.now().toISOString();
  if (!(await authorizeOrAudit(dependencies, input, "rollback", occurredAt))) {
    return Object.freeze({ ok: false, reason: "access_denied" });
  }
  let current: ReleaseManifest | null;
  let predecessor: ReleaseManifest | null;
  try {
    [current, predecessor] = await Promise.all([
      dependencies.store.getById(input.releaseId),
      dependencies.store.getById(input.predecessorReleaseId),
    ]);
  } catch {
    return appendFailure(
      dependencies,
      input,
      "rollback",
      "dependency_unavailable",
      occurredAt,
    );
  }
  if (current === null || predecessor === null) {
    return appendFailure(
      dependencies,
      input,
      "rollback",
      "release_unavailable",
      occurredAt,
    );
  }
  if (
    current.revision !== input.expectedRevision ||
    predecessor.revision !== input.expectedPredecessorRevision
  ) {
    return appendFailure(
      dependencies,
      input,
      "rollback",
      "conflict",
      occurredAt,
    );
  }

  let plan: RollbackPlan;
  try {
    plan = planReleaseRollback(current, predecessor, {
      at: occurredAt,
      disposition: input.disposition,
      notice: { noticeId: input.noticeId, reasonCode: input.reasonCode },
    });
  } catch {
    return appendFailure(
      dependencies,
      input,
      "rollback",
      "invalid_transition",
      occurredAt,
    );
  }
  try {
    if (
      !(await verifyRetainedEvidence(
        dependencies.evidenceVerifier,
        plan.releaseToRestore,
      ))
    ) {
      return appendFailure(
        dependencies,
        input,
        "rollback",
        "evidence_gate_failed",
        occurredAt,
      );
    }
    if (
      (await dependencies.contentVerifier.verify(plan.releaseToRestore)) !==
      "verified"
    ) {
      return appendFailure(
        dependencies,
        input,
        "rollback",
        "content_gate_failed",
        occurredAt,
      );
    }
    if (
      !(await verifyReviewedNotice(
        dependencies.contentVerifier,
        plan.releaseToDeactivate,
      ))
    ) {
      return appendFailure(
        dependencies,
        input,
        "rollback",
        "content_gate_failed",
        occurredAt,
      );
    }
    if (
      !(await verifyArtifact(
        dependencies.artifactAccess,
        plan.releaseToRestore,
      ))
    ) {
      return appendFailure(
        dependencies,
        input,
        "rollback",
        "artifact_gate_failed",
        occurredAt,
      );
    }
  } catch {
    return appendFailure(
      dependencies,
      input,
      "rollback",
      "dependency_unavailable",
      occurredAt,
    );
  }
  const committed = await dependencies.store.commitRollback({
    expectedCurrentReleaseId: current.releaseId,
    expectedCurrentRevision: input.expectedRevision,
    expectedPredecessorRevision: input.expectedPredecessorRevision,
    plan,
    revokeActiveDownloadGrantsForReleaseId: current.releaseId,
    audit: auditFor(
      dependencies,
      input,
      "rollback",
      "succeeded",
      "allowed",
      occurredAt,
    ),
  });
  return committed === "committed"
    ? Object.freeze({ ok: true, manifest: plan.releaseToRestore })
    : appendFailure(dependencies, input, "rollback", "conflict", occurredAt);
}
