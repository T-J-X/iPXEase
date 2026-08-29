import type { CurrentPrincipal } from "@/contracts/auth";
import type { EmailIntent, EmailIntentId } from "@/contracts/email";
import type { Clock } from "@/contracts/gateways/clock";
import type {
  IsoDateTime,
  LocaleCode,
  OpaqueReference,
  RequestId,
  Sha256Digest,
} from "@/contracts/shared";
import type {
  SubmitSupportRequestCommand,
  SubmitSupportRequestResult,
  SupportCategory,
  SupportRequestReceiptDto,
} from "@/contracts/support";
import type { EnqueueEmailIntent } from "@/features/email/public";
import type { SafeErrorReport, SafeErrorReportInput } from "@/lib/observability/report-safe-error";
import {
  createAuditContext,
  type AuditOutcome,
  type AuditReason,
  type SecurityAuditSink,
} from "@/lib/security/audit";
import {
  evaluateSensitiveRequest,
  getSensitiveResponsePolicy,
  type SensitiveResponsePolicy,
} from "@/lib/security/cache-policy";
import {
  verifyBrowserMutation,
  type CsrfEvidence,
  type OriginHeaderReader,
} from "@/lib/security/origin";
import {
  consumeRateLimit,
  type AtomicRateLimitStore,
  type OpaqueRateLimitSubject,
  type RateLimitSubjects,
} from "@/lib/security/rate-limit";
import {
  mapSecurityFailure,
  problemActionResult,
  successActionResult,
  validationActionResult,
  type SecurityFailure,
} from "@/lib/security/safe-problem";

import {
  INITIAL_SUPPORT_ACTION_STATE,
  type SupportActionState,
  type SupportActionSuccess,
  type SupportSubmissionInput,
  type SupportTopic,
} from "./types";
import { validateSupportFormData } from "./validation";

export type SubmitSupportRequestCommandHandler = (
  command: SubmitSupportRequestCommand,
) => Promise<SubmitSupportRequestResult>;

export interface SupportRequestContext {
  readonly principal: CurrentPrincipal;
  readonly locale: LocaleCode;
  readonly method: string;
  readonly headers: OriginHeaderReader;
  readonly trustedOrigins: readonly string[];
  readonly csrf: CsrfEvidence;
}

export type SupportRateLimitSubjects = RateLimitSubjects &
  Readonly<{
    account: OpaqueRateLimitSubject;
    network: OpaqueRateLimitSubject;
  }>;

export interface SupportRateLimitIdentityInput {
  readonly submittedAccountIdentifier: string;
}

export interface SupportActionDependencies {
  readonly clock: Clock;
  readonly createRequestId: () => RequestId;
  readonly createAuditEventId: () => string;
  readonly createEmailIntentId: () => EmailIntentId;
  readonly digestEmailIntentDedupeKey: (idempotencyKey: OpaqueReference) => Sha256Digest;
  readonly resolveRequestContext: (requestId: RequestId) => Promise<SupportRequestContext>;
  readonly applySensitiveResponsePolicy: (policy: SensitiveResponsePolicy) => void | Promise<void>;
  readonly privacyCollectionApproved: (at: IsoDateTime) => Promise<boolean>;
  readonly rateLimitStore: AtomicRateLimitStore;
  /** Normalises identifiers and returns versioned HMACs; raw email and IP never leave the adapter. */
  readonly resolveRateLimitSubjects: (
    input: SupportRateLimitIdentityInput,
    principal: CurrentPrincipal,
  ) => Promise<SupportRateLimitSubjects>;
  readonly auditSink: SecurityAuditSink;
  readonly submitSupportRequest: SubmitSupportRequestCommandHandler;
  readonly enqueueEmailIntent: EnqueueEmailIntent;
  readonly reportSafeError: (error: unknown, input: SafeErrorReportInput) => SafeErrorReport;
}

const SUPPORT_CATEGORY_BY_TOPIC = Object.freeze({
  "account-access": "account",
  "licensing-activation": "licensing",
  "billing-purchase": "billing",
  "release-download": "download",
  "security-concern": "security",
  other: "other",
} satisfies Readonly<Record<SupportTopic, SupportCategory>>);

const SUPPORT_SUBJECT_BY_TOPIC = Object.freeze({
  "account-access": "Account access support",
  "licensing-activation": "Licensing and activation support",
  "billing-purchase": "Billing and purchase support",
  "release-download": "Release and download support",
  "security-concern": "Security concern",
  other: "Support request",
} satisfies Readonly<Record<SupportTopic, string>>);

const SUPPORT_CATEGORY_LABEL_BY_TOPIC = Object.freeze({
  "account-access": "Account access",
  "licensing-activation": "Licensing or activation",
  "billing-purchase": "Billing or purchase",
  "release-download": "Release or download",
  "security-concern": "Security concern",
  other: "Other support",
} satisfies Readonly<Record<SupportTopic, string>>);

function reportFailure(
  dependencies: SupportActionDependencies,
  error: unknown,
  requestId: RequestId,
  severity: "error" | "warning" = "error",
): SafeErrorReport {
  return dependencies.reportSafeError(error, {
    code: "support_submission_failed",
    component: "support",
    requestId,
    routeClass: "support-sensitive",
    severity,
  });
}

function failureResult(
  dependencies: SupportActionDependencies,
  failure: SecurityFailure,
  requestId: RequestId,
  error: unknown,
  options: Readonly<{
    retryAfterSeconds?: number;
    severity?: "error" | "warning";
  }> = {},
): SupportActionState {
  const report = reportFailure(dependencies, error, requestId, options.severity);
  return problemActionResult<SupportActionSuccess>(
    mapSecurityFailure(
      failure,
      report.reference,
      options.retryAfterSeconds === undefined
        ? {}
        : { retryAfterSeconds: options.retryAfterSeconds },
    ),
  );
}

function privacyGateResult(requestId: RequestId): SupportActionState {
  return problemActionResult<SupportActionSuccess>(
    mapSecurityFailure("dependency_unavailable", requestId),
  );
}

function commandFor(
  input: SupportSubmissionInput,
  context: SupportRequestContext,
  requestId: RequestId,
): SubmitSupportRequestCommand {
  return Object.freeze({
    principal: context.principal,
    requestId,
    idempotencyKey: input.idempotencyKey,
    category: SUPPORT_CATEGORY_BY_TOPIC[input.topic],
    contactEmail: input.email,
    ...(input.name ? { displayName: input.name } : {}),
    subject: SUPPORT_SUBJECT_BY_TOPIC[input.topic],
    message: input.message,
    locale: context.locale,
    consentToReply: true,
  });
}

async function emitAuditSafely(
  dependencies: SupportActionDependencies,
  input: Readonly<{
    requestId: RequestId;
    occurredAt: IsoDateTime;
    networkKey: OpaqueRateLimitSubject;
    outcome: AuditOutcome;
    reason: AuditReason;
    targetId: string;
  }>,
): Promise<void> {
  try {
    await dependencies.auditSink.emit(
      createAuditContext({
        eventId: dependencies.createAuditEventId(),
        requestId: input.requestId,
        event: "support.submit",
        outcome: input.outcome,
        reason: input.reason,
        targetType: "support_request",
        targetId: input.targetId,
        networkKey: input.networkKey,
        occurredAt: new Date(input.occurredAt),
      }),
    );
  } catch (error) {
    reportFailure(dependencies, error, input.requestId, "warning");
  }
}

async function enqueueAcknowledgement(
  dependencies: SupportActionDependencies,
  input: SupportSubmissionInput,
  command: SubmitSupportRequestCommand,
  receipt: SupportRequestReceiptDto,
): Promise<"queued" | "delayed"> {
  try {
    // A duplicate persistence receipt intentionally reuses the digest-backed
    // intent key. The outbox can deduplicate a prior enqueue or heal one that
    // failed after the support request committed.
    const intent = Object.freeze({
      id: dependencies.createEmailIntentId(),
      kind: "support_acknowledgement",
      recipient: Object.freeze({
        address: command.contactEmail,
        ...(command.displayName ? { displayName: command.displayName } : {}),
      }),
      locale: command.locale,
      occurredAt: receipt.submittedAt,
      dedupeKeyDigest: dependencies.digestEmailIntentDedupeKey(input.idempotencyKey),
      presentation: Object.freeze({
        supportReference: receipt.reference,
        categoryLabel: SUPPORT_CATEGORY_LABEL_BY_TOPIC[input.topic],
      }),
    } satisfies EmailIntent);
    await dependencies.enqueueEmailIntent(intent);
    return "queued";
  } catch (error) {
    // The request already committed. Never invite a duplicate submission just
    // because its acknowledgement enqueue path is degraded.
    reportFailure(dependencies, error, command.requestId);
    return "delayed";
  }
}

/**
 * Framework-independent support action core. The top-level Server Action is a
 * thin composition wrapper supplied once W03/W05/W07/W19/W20 are integrated.
 *
 * ASVS 2.4.1: canonical distributed rate limiting precedes storage/email.
 * ASVS 3.5.1/3.5.3: mutation origin and CSRF evidence fail closed.
 * ASVS 14.2.3/16.2.5: no form data enters analytics or error reporting.
 * ASVS 16.5.1/16.5.3: failures use W07 allowlisted public problem states.
 */
export async function executeSupportSubmission(
  dependencies: SupportActionDependencies,
  _previousState: SupportActionState = INITIAL_SUPPORT_ACTION_STATE,
  formData: FormData,
): Promise<SupportActionState> {
  const requestId = dependencies.createRequestId();

  let context: SupportRequestContext;
  try {
    await dependencies.applySensitiveResponsePolicy(getSensitiveResponsePolicy("security_action"));
    context = await dependencies.resolveRequestContext(requestId);
  } catch (error) {
    return failureResult(dependencies, "dependency_unavailable", requestId, error);
  }

  if (context.principal.requestId !== requestId) {
    return failureResult(
      dependencies,
      "internal",
      requestId,
      new Error("Support principal request identity mismatch"),
    );
  }

  const sensitiveRequest = evaluateSensitiveRequest(context.headers);
  if (!sensitiveRequest.allowed) {
    return failureResult(dependencies, "invalid_request", requestId, sensitiveRequest.reason, {
      severity: "warning",
    });
  }

  const origin = verifyBrowserMutation({
    method: context.method,
    headers: context.headers,
    trustedOrigins: context.trustedOrigins,
    csrf: context.csrf,
  });
  if (!origin.allowed) {
    return failureResult(dependencies, "forbidden", requestId, origin.reason, {
      severity: "warning",
    });
  }

  const validation = validateSupportFormData(formData);
  if (!validation.success) {
    return validationActionResult(
      mapSecurityFailure("validation_failed", requestId),
      validation.fieldErrors,
    );
  }

  let now: IsoDateTime;
  try {
    now = dependencies.clock.now();
    if (!(await dependencies.privacyCollectionApproved(now))) {
      return privacyGateResult(requestId);
    }
  } catch (error) {
    return failureResult(dependencies, "dependency_unavailable", requestId, error);
  }

  if (validation.data.honeypotTriggered) {
    return successActionResult<SupportActionSuccess>(
      { outcome: "accepted", confirmation: "delayed" },
      requestId,
    );
  }

  let subjects: SupportRateLimitSubjects;
  try {
    subjects = await dependencies.resolveRateLimitSubjects(
      { submittedAccountIdentifier: validation.data.email },
      context.principal,
    );
    const decision = await consumeRateLimit(
      dependencies.rateLimitStore,
      "support.submit",
      subjects,
    );
    if (!decision.allowed) {
      await emitAuditSafely(dependencies, {
        requestId,
        occurredAt: now,
        networkKey: subjects.network,
        outcome: "denied",
        reason: "rate_limited",
        targetId: validation.data.idempotencyKey,
      });
      return failureResult(dependencies, "rate_limited", requestId, "rate_limited", {
        retryAfterSeconds: decision.retryAfterSeconds,
        severity: "warning",
      });
    }
  } catch (error) {
    return failureResult(dependencies, "dependency_unavailable", requestId, error);
  }

  const command = commandFor(validation.data, context, requestId);
  let result: SubmitSupportRequestResult;
  try {
    result = await dependencies.submitSupportRequest(command);
  } catch (error) {
    await emitAuditSafely(dependencies, {
      requestId,
      occurredAt: now,
      networkKey: subjects.network,
      outcome: "failed",
      reason: "dependency_failure",
      targetId: validation.data.idempotencyKey,
    });
    return failureResult(dependencies, "dependency_unavailable", requestId, error);
  }

  if (result.status === "failed") {
    const rateLimited = result.problem.code === "rate_limited";
    await emitAuditSafely(dependencies, {
      requestId,
      occurredAt: now,
      networkKey: subjects.network,
      outcome: rateLimited ? "denied" : "failed",
      reason: rateLimited ? "rate_limited" : "dependency_failure",
      targetId: validation.data.idempotencyKey,
    });
    if (result.problem.code === "invalid_request") {
      reportFailure(dependencies, result.problem.code, requestId, "warning");
      return validationActionResult(mapSecurityFailure("validation_failed", requestId), {
        form: ["invalid"],
      });
    }
    if (result.problem.retryAfterSeconds === undefined) {
      return failureResult(
        dependencies,
        rateLimited ? "rate_limited" : "dependency_unavailable",
        requestId,
        result.problem.code,
        { severity: rateLimited ? "warning" : "error" },
      );
    }
    return failureResult(
      dependencies,
      rateLimited ? "rate_limited" : "dependency_unavailable",
      requestId,
      result.problem.code,
      {
        retryAfterSeconds: result.problem.retryAfterSeconds,
        severity: rateLimited ? "warning" : "error",
      },
    );
  }

  if (result.status !== "succeeded") {
    await emitAuditSafely(dependencies, {
      requestId,
      occurredAt: now,
      networkKey: subjects.network,
      outcome: "failed",
      reason: "dependency_failure",
      targetId: validation.data.idempotencyKey,
    });
    return failureResult(dependencies, "dependency_unavailable", requestId, result.status);
  }

  await emitAuditSafely(dependencies, {
    requestId,
    occurredAt: now,
    networkKey: subjects.network,
    outcome: "succeeded",
    reason: "allowed",
    targetId: result.data.reference,
  });

  const confirmation = await enqueueAcknowledgement(
    dependencies,
    validation.data,
    command,
    result.data,
  );

  return successActionResult<SupportActionSuccess>(
    {
      outcome: "accepted",
      supportReference: result.data.reference,
      confirmation,
    },
    requestId,
  );
}
