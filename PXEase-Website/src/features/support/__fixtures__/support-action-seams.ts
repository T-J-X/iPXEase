import { z } from "zod";

import type { EmailIntent, EmailIntentId } from "@/contracts/email";
import type { PersistSupportRequestResult, SupportRepository } from "@/contracts/gateways/support";
import type { IsoDateTime, LocaleCode, Sha256Digest } from "@/contracts/shared";
import type { PersistedSupportRequest, SupportRequestId } from "@/contracts/support";
import { createFakeEmailOutbox } from "@/features/email/__fixtures__/fake-email-outbox";
import type { EnqueueEmailIntent } from "@/features/email/public";
import type { SafeErrorReport, SafeErrorReportInput } from "@/lib/observability/report-safe-error";
import { createRequestId } from "@/lib/observability/request-id";
import type { SecurityAuditContext } from "@/lib/security/audit";
import type { SensitiveResponsePolicy } from "@/lib/security/cache-policy";
import {
  asOpaqueRateLimitSubject,
  type AtomicRateLimitStore,
  type RateLimitRequest,
} from "@/lib/security/rate-limit";

import type {
  SupportActionDependencies,
  SupportRateLimitIdentityInput,
} from "../submit-support-request";

// integration-seam: W05 @/contracts/* and @/contracts/gateways/*.
// Checked synthetic branded values exist only in this test fixture.
const requestId = createRequestId(() => "00000000-0000-4000-8000-000000000021");
export const syntheticNow = z
  .custom<IsoDateTime>((value) => typeof value === "string")
  .parse("2026-08-29T12:00:00+01:00");
export const syntheticLocale = z
  .custom<LocaleCode>((value) => typeof value === "string")
  .parse("en-GB");
const syntheticEmailIntentId = z
  .custom<EmailIntentId>((value) => typeof value === "string")
  .parse("00000000-0000-4000-8000-000000000019");
const syntheticDedupeDigest = z
  .custom<Sha256Digest>((value) => typeof value === "string")
  .parse("b5c9e6f10f726bbc62f932e8b21b78bd39354b048d5fc3f505246f8337475af4");
const syntheticSupportRequestId = z
  .custom<SupportRequestId>((value) => typeof value === "string")
  .parse("00000000-0000-4000-8000-000000000021");
const syntheticRetentionExpiresAt = z
  .custom<IsoDateTime>((value) => typeof value === "string")
  .parse("2026-09-28T12:00:00+01:00");

export const syntheticPersistedSupportRequest: PersistedSupportRequest = Object.freeze({
  id: syntheticSupportRequestId,
  reference: "SUP-SYNTHETIC-0001",
  state: "received",
  createdAt: syntheticNow,
  retentionExpiresAt: syntheticRetentionExpiresAt,
});

export function validSupportFormData(): FormData {
  const formData = new FormData();
  formData.set("idempotencyKey", "synthetic_submission_0001");
  formData.set("name", "Mina Shah");
  formData.set("email", "amina@example.test");
  formData.set("topic", "security-concern");
  formData.set(
    "message",
    "I found an unexpected public behavior and can describe safe reproduction steps.",
  );
  formData.set("consent", "support-contact-v1");
  formData.set("company", "");
  return formData;
}

export interface SupportActionFixture {
  readonly dependencies: SupportActionDependencies;
  readonly appliedPolicies: SensitiveResponsePolicy[];
  readonly auditEvents: SecurityAuditContext[];
  readonly commands: Parameters<SupportRepository["create"]>[0][];
  readonly dedupeKeys: Parameters<SupportActionDependencies["digestEmailIntentDedupeKey"]>[0][];
  readonly enqueuedIntents: readonly EmailIntent[];
  readonly rateLimitIdentityInputs: SupportRateLimitIdentityInput[];
  readonly rateLimitRequests: RateLimitRequest[];
  readonly reports: SafeErrorReportInput[];
}

export function createSupportActionFixture(
  overrides: Partial<SupportActionDependencies> = {},
): SupportActionFixture {
  const appliedPolicies: SensitiveResponsePolicy[] = [];
  const auditEvents: SecurityAuditContext[] = [];
  const commands: Parameters<SupportRepository["create"]>[0][] = [];
  const dedupeKeys: Parameters<SupportActionDependencies["digestEmailIntentDedupeKey"]>[0][] = [];
  const emailOutbox = createFakeEmailOutbox();
  const rateLimitIdentityInputs: SupportRateLimitIdentityInput[] = [];
  const rateLimitRequests: RateLimitRequest[] = [];
  const reports: SafeErrorReportInput[] = [];

  const rateLimitStore: AtomicRateLimitStore = {
    async consume(requests) {
      rateLimitRequests.push(...requests);
      return requests.map((entry) => ({
        key: entry.key,
        allowed: true,
        remaining: 2,
        retryAfterSeconds: null,
      }));
    },
  };

  const persistResult: PersistSupportRequestResult = {
    disposition: "created",
    request: syntheticPersistedSupportRequest,
  };

  // integration-seam: W19 @/features/email/public.
  const enqueueEmailIntent: EnqueueEmailIntent = async (intent) => {
    return emailOutbox.enqueue(intent);
  };

  // integration-seam: W20 @/lib/observability/report-safe-error.
  const reportSafeError = (_error: unknown, input: SafeErrorReportInput): SafeErrorReport => {
    reports.push(input);
    return {
      code: input.code,
      reference: "safe_test_reference",
      requestId,
    };
  };

  const dependencies: SupportActionDependencies = {
    clock: { now: () => syntheticNow },
    createRequestId: () => requestId,
    createAuditEventId: () => "audit-event-synthetic-0001",
    createEmailIntentId: () => syntheticEmailIntentId,
    digestEmailIntentDedupeKey(idempotencyKey) {
      dedupeKeys.push(idempotencyKey);
      return syntheticDedupeDigest;
    },
    async resolveRequestContext(resolvedRequestId) {
      return {
        principal: { kind: "anonymous", requestId: resolvedRequestId },
        locale: syntheticLocale,
        method: "POST",
        headers: new Headers({
          origin: "https://ipxease.test",
          "sec-fetch-site": "same-origin",
        }),
        trustedOrigins: ["https://ipxease.test"],
        csrf: { mechanism: "next_server_action", verified: true },
      };
    },
    async privacyCollectionApproved() {
      return true;
    },
    applySensitiveResponsePolicy(policy) {
      appliedPolicies.push(policy);
    },
    rateLimitStore,
    async resolveRateLimitSubjects(input) {
      rateLimitIdentityInputs.push(input);
      return {
        network: asOpaqueRateLimitSubject("h1_synthetic_network_subject_0001"),
        account: asOpaqueRateLimitSubject("h1_synthetic_account_subject_0001"),
      };
    },
    auditSink: {
      async emit(event) {
        auditEvents.push(event);
      },
    },
    supportRepository: {
      async create(command) {
        commands.push(command);
        return persistResult;
      },
      async markDeletionPending() {},
    },
    enqueueEmailIntent,
    reportSafeError,
    ...overrides,
  };

  return {
    dependencies,
    appliedPolicies,
    auditEvents,
    commands,
    dedupeKeys,
    get enqueuedIntents() {
      return emailOutbox.intents();
    },
    rateLimitIdentityInputs,
    rateLimitRequests,
    reports,
  };
}
