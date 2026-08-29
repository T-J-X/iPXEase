/** Distributed, atomic rate-limit policy and storage contract. */

export const RATE_LIMIT_OPERATIONS = Object.freeze([
  "auth.register",
  "auth.login",
  "auth.passkey.authenticate",
  "auth.passkey.enrol",
  "auth.session.revoke",
  "auth.profile.update",
  "auth.password_change",
  "auth.email_change",
  "auth.verification.request",
  "auth.verification.consume",
  "auth.password_reset.request",
  "auth.password_reset.consume",
  "auth.mfa.verify",
  "auth.mfa.recovery",
  "billing.checkout.create",
  "billing.portal.create",
  "billing.subscription.change",
  "licence.reveal",
  "licence.rotate",
  "device.deactivate",
  "licence.activation",
  "download.issue",
  "download.artifact_transfer",
  "organisation.create",
  "organisation.delete",
  "organisation.invitation.manage",
  "organisation.invitation.accept",
  "security.csp_report",
  "webhook.paddle",
  "webhook.keygen",
  "support.submit",
] as const);

export type RateLimitOperation = (typeof RATE_LIMIT_OPERATIONS)[number];
export type RateLimitDimension =
  "global" | "network" | "account" | "principal" | "organisation" | "resource" | "provider";

export interface RateLimitRule {
  readonly dimension: RateLimitDimension;
  readonly max: number;
  readonly windowSeconds: number;
}

export interface RateLimitPolicy {
  readonly operation: RateLimitOperation;
  readonly rules: readonly RateLimitRule[];
}

function policy(operation: RateLimitOperation, rules: readonly RateLimitRule[]): RateLimitPolicy {
  return Object.freeze({
    operation,
    rules: Object.freeze(rules.map((rule) => Object.freeze({ ...rule }))),
  });
}

export const RATE_LIMIT_POLICIES = Object.freeze({
  "auth.register": policy("auth.register", [
    { dimension: "network", max: 5, windowSeconds: 60 * 60 },
    { dimension: "account", max: 3, windowSeconds: 60 * 60 },
    { dimension: "global", max: 500, windowSeconds: 60 },
  ]),
  "auth.login": policy("auth.login", [
    { dimension: "network", max: 10, windowSeconds: 60 },
    { dimension: "account", max: 5, windowSeconds: 15 * 60 },
    { dimension: "global", max: 1_000, windowSeconds: 60 },
  ]),
  "auth.passkey.authenticate": policy("auth.passkey.authenticate", [
    { dimension: "network", max: 20, windowSeconds: 5 * 60 },
    { dimension: "account", max: 10, windowSeconds: 5 * 60 },
    { dimension: "global", max: 1_000, windowSeconds: 60 },
  ]),
  "auth.passkey.enrol": policy("auth.passkey.enrol", [
    { dimension: "principal", max: 5, windowSeconds: 60 * 60 },
  ]),
  "auth.session.revoke": policy("auth.session.revoke", [
    { dimension: "principal", max: 20, windowSeconds: 15 * 60 },
    { dimension: "account", max: 50, windowSeconds: 60 * 60 },
  ]),
  "auth.profile.update": policy("auth.profile.update", [
    { dimension: "principal", max: 20, windowSeconds: 15 * 60 },
    { dimension: "account", max: 50, windowSeconds: 60 * 60 },
    { dimension: "global", max: 2_000, windowSeconds: 60 },
  ]),
  "auth.password_change": policy("auth.password_change", [
    { dimension: "network", max: 20, windowSeconds: 60 * 60 },
    { dimension: "principal", max: 5, windowSeconds: 60 * 60 },
    { dimension: "account", max: 5, windowSeconds: 60 * 60 },
    { dimension: "global", max: 1_000, windowSeconds: 60 },
  ]),
  "auth.email_change": policy("auth.email_change", [
    { dimension: "network", max: 10, windowSeconds: 60 * 60 },
    { dimension: "principal", max: 3, windowSeconds: 60 * 60 },
    { dimension: "account", max: 3, windowSeconds: 60 * 60 },
    { dimension: "resource", max: 3, windowSeconds: 24 * 60 * 60 },
    { dimension: "global", max: 500, windowSeconds: 60 },
  ]),
  "auth.verification.request": policy("auth.verification.request", [
    { dimension: "network", max: 10, windowSeconds: 15 * 60 },
    { dimension: "account", max: 3, windowSeconds: 15 * 60 },
    { dimension: "global", max: 500, windowSeconds: 60 },
  ]),
  "auth.verification.consume": policy("auth.verification.consume", [
    { dimension: "network", max: 20, windowSeconds: 15 * 60 },
    { dimension: "account", max: 5, windowSeconds: 15 * 60 },
    { dimension: "global", max: 1_000, windowSeconds: 60 },
  ]),
  "auth.password_reset.request": policy("auth.password_reset.request", [
    { dimension: "network", max: 10, windowSeconds: 15 * 60 },
    { dimension: "account", max: 3, windowSeconds: 15 * 60 },
    { dimension: "global", max: 500, windowSeconds: 60 },
  ]),
  "auth.password_reset.consume": policy("auth.password_reset.consume", [
    { dimension: "network", max: 20, windowSeconds: 15 * 60 },
    { dimension: "account", max: 5, windowSeconds: 15 * 60 },
    { dimension: "global", max: 1_000, windowSeconds: 60 },
  ]),
  "auth.mfa.verify": policy("auth.mfa.verify", [
    { dimension: "network", max: 20, windowSeconds: 5 * 60 },
    { dimension: "account", max: 5, windowSeconds: 5 * 60 },
    { dimension: "global", max: 1_000, windowSeconds: 60 },
  ]),
  "auth.mfa.recovery": policy("auth.mfa.recovery", [
    { dimension: "network", max: 10, windowSeconds: 15 * 60 },
    { dimension: "account", max: 5, windowSeconds: 15 * 60 },
    { dimension: "global", max: 500, windowSeconds: 60 },
  ]),
  "billing.checkout.create": policy("billing.checkout.create", [
    { dimension: "network", max: 20, windowSeconds: 15 * 60 },
    { dimension: "principal", max: 10, windowSeconds: 15 * 60 },
    { dimension: "account", max: 10, windowSeconds: 15 * 60 },
    { dimension: "global", max: 1_000, windowSeconds: 60 },
  ]),
  "billing.portal.create": policy("billing.portal.create", [
    { dimension: "principal", max: 10, windowSeconds: 15 * 60 },
    { dimension: "account", max: 20, windowSeconds: 60 * 60 },
    { dimension: "global", max: 1_000, windowSeconds: 60 },
  ]),
  "billing.subscription.change": policy("billing.subscription.change", [
    { dimension: "principal", max: 10, windowSeconds: 60 * 60 },
    { dimension: "resource", max: 20, windowSeconds: 60 * 60 },
    { dimension: "global", max: 1_000, windowSeconds: 60 },
  ]),
  "licence.reveal": policy("licence.reveal", [
    { dimension: "principal", max: 5, windowSeconds: 15 * 60 },
    { dimension: "organisation", max: 20, windowSeconds: 15 * 60 },
  ]),
  "licence.rotate": policy("licence.rotate", [
    { dimension: "principal", max: 3, windowSeconds: 60 * 60 },
    { dimension: "organisation", max: 10, windowSeconds: 60 * 60 },
  ]),
  "device.deactivate": policy("device.deactivate", [
    { dimension: "principal", max: 10, windowSeconds: 15 * 60 },
    { dimension: "organisation", max: 50, windowSeconds: 15 * 60 },
  ]),
  "licence.activation": policy("licence.activation", [
    { dimension: "network", max: 60, windowSeconds: 60 * 60 },
    { dimension: "resource", max: 20, windowSeconds: 60 * 60 },
    { dimension: "global", max: 5_000, windowSeconds: 60 },
  ]),
  "download.issue": policy("download.issue", [
    { dimension: "principal", max: 20, windowSeconds: 60 },
    { dimension: "resource", max: 60, windowSeconds: 60 * 60 },
    { dimension: "global", max: 2_000, windowSeconds: 60 },
  ]),
  "download.artifact_transfer": policy("download.artifact_transfer", [
    { dimension: "network", max: 120, windowSeconds: 60 },
    { dimension: "resource", max: 600, windowSeconds: 60 },
    { dimension: "global", max: 20_000, windowSeconds: 60 },
  ]),
  "organisation.create": policy("organisation.create", [
    { dimension: "network", max: 5, windowSeconds: 60 * 60 },
    { dimension: "account", max: 3, windowSeconds: 24 * 60 * 60 },
    { dimension: "principal", max: 3, windowSeconds: 24 * 60 * 60 },
    { dimension: "global", max: 100, windowSeconds: 60 },
  ]),
  "organisation.delete": policy("organisation.delete", [
    { dimension: "principal", max: 2, windowSeconds: 24 * 60 * 60 },
    { dimension: "organisation", max: 2, windowSeconds: 24 * 60 * 60 },
    { dimension: "global", max: 100, windowSeconds: 60 },
  ]),
  "organisation.invitation.manage": policy("organisation.invitation.manage", [
    { dimension: "principal", max: 20, windowSeconds: 60 * 60 },
    { dimension: "organisation", max: 100, windowSeconds: 60 * 60 },
    { dimension: "resource", max: 5, windowSeconds: 24 * 60 * 60 },
    { dimension: "global", max: 1_000, windowSeconds: 60 },
  ]),
  "organisation.invitation.accept": policy("organisation.invitation.accept", [
    { dimension: "network", max: 20, windowSeconds: 15 * 60 },
    { dimension: "account", max: 10, windowSeconds: 15 * 60 },
    { dimension: "resource", max: 10, windowSeconds: 15 * 60 },
    { dimension: "global", max: 1_000, windowSeconds: 60 },
  ]),
  "security.csp_report": policy("security.csp_report", [
    { dimension: "network", max: 120, windowSeconds: 60 },
    { dimension: "global", max: 5_000, windowSeconds: 60 },
  ]),
  "webhook.paddle": policy("webhook.paddle", [
    { dimension: "network", max: 300, windowSeconds: 60 },
    { dimension: "provider", max: 10_000, windowSeconds: 60 },
  ]),
  "webhook.keygen": policy("webhook.keygen", [
    { dimension: "network", max: 300, windowSeconds: 60 },
    { dimension: "provider", max: 10_000, windowSeconds: 60 },
  ]),
  "support.submit": policy("support.submit", [
    { dimension: "network", max: 5, windowSeconds: 60 * 60 },
    { dimension: "account", max: 3, windowSeconds: 60 * 60 },
    { dimension: "global", max: 100, windowSeconds: 60 },
  ]),
} satisfies Readonly<Record<RateLimitOperation, RateLimitPolicy>>);

declare const opaqueRateLimitSubjectBrand: unique symbol;
export type OpaqueRateLimitSubject = string & {
  readonly [opaqueRateLimitSubjectBrand]: true;
};

const OPAQUE_SUBJECT_PATTERN = /^h1_[A-Za-z0-9_-]{20,128}$/u;

export function isOpaqueRateLimitSubject(value: unknown): value is OpaqueRateLimitSubject {
  return typeof value === "string" && OPAQUE_SUBJECT_PATTERN.test(value);
}

/** Accepts only a versioned HMAC/pseudonymous token, never email, IP, key or raw token. */
export function asOpaqueRateLimitSubject(value: string): OpaqueRateLimitSubject {
  if (!isOpaqueRateLimitSubject(value)) {
    throw new Error("Rate-limit subjects must be versioned pseudonymous values");
  }
  return value;
}

export interface RateLimitSubjects {
  readonly network?: OpaqueRateLimitSubject;
  readonly account?: OpaqueRateLimitSubject;
  readonly principal?: OpaqueRateLimitSubject;
  readonly organisation?: OpaqueRateLimitSubject;
  readonly resource?: OpaqueRateLimitSubject;
  readonly provider?: "paddle" | "keygen";
}

export interface RateLimitRequest {
  readonly key: string;
  readonly operation: RateLimitOperation;
  readonly dimension: RateLimitDimension;
  readonly max: number;
  readonly windowSeconds: number;
}

function subjectForDimension(dimension: RateLimitDimension, subjects: RateLimitSubjects): string {
  if (dimension === "global") return "all";
  const subject = subjects[dimension];
  if (subject === undefined) throw new Error(`Missing ${dimension} rate-limit subject`);
  if (dimension === "provider") {
    if (subject !== "paddle" && subject !== "keygen") {
      throw new Error("Rate-limit provider must be allowlisted");
    }
    return subject;
  }
  if (typeof subject !== "string" || !OPAQUE_SUBJECT_PATTERN.test(subject)) {
    throw new Error(`Invalid ${dimension} rate-limit subject`);
  }
  return subject;
}

export function buildRateLimitRequests(
  operation: RateLimitOperation,
  subjects: RateLimitSubjects,
): readonly RateLimitRequest[] {
  const selected = RATE_LIMIT_POLICIES[operation];
  return Object.freeze(
    selected.rules.map((rule) =>
      Object.freeze({
        key: `ipxease:v1:${operation}:${rule.dimension}:${subjectForDimension(rule.dimension, subjects)}`,
        operation,
        dimension: rule.dimension,
        max: rule.max,
        windowSeconds: rule.windowSeconds,
      }),
    ),
  );
}

export interface RateLimitCounterResult {
  readonly key: string;
  readonly allowed: boolean;
  readonly remaining: number;
  readonly retryAfterSeconds: number | null;
}

/**
 * The implementation must check and increment all supplied counters atomically
 * in shared storage. In-memory/module-scope stores are not conforming in a
 * serverless or multi-instance deployment.
 */
export interface AtomicRateLimitStore {
  consume(requests: readonly RateLimitRequest[]): Promise<readonly RateLimitCounterResult[]>;
}

export type RateLimitDecision =
  | Readonly<{ allowed: true; remaining: number }>
  | Readonly<{ allowed: false; retryAfterSeconds: number }>;

export class RateLimitStoreError extends Error {
  override readonly name = "RateLimitStoreError";
}

export async function consumeRateLimit(
  store: AtomicRateLimitStore,
  operation: RateLimitOperation,
  subjects: RateLimitSubjects,
): Promise<RateLimitDecision> {
  const requests = buildRateLimitRequests(operation, subjects);
  const results = await store.consume(requests);
  if (
    results.length !== requests.length ||
    results.some(
      (result, index) =>
        result.key !== requests[index]?.key ||
        typeof result.allowed !== "boolean" ||
        !Number.isFinite(result.remaining) ||
        result.remaining < 0 ||
        (result.retryAfterSeconds !== null &&
          (!Number.isFinite(result.retryAfterSeconds) || result.retryAfterSeconds < 0)),
    )
  ) {
    throw new RateLimitStoreError("Rate-limit storage returned an invalid result set");
  }

  const denied = results.filter((result) => !result.allowed);
  if (denied.length > 0) {
    const retryAfterSeconds = Math.max(
      1,
      ...denied.map((result) => Math.ceil(result.retryAfterSeconds ?? 1)),
    );
    return Object.freeze({ allowed: false, retryAfterSeconds });
  }

  return Object.freeze({
    allowed: true,
    remaining: Math.max(0, Math.min(...results.map((result) => result.remaining))),
  });
}

/** Better Auth 1.7.2 customStorage shape; consume must be atomic. */
export interface BetterAuthAtomicRateLimitStorage {
  consume(
    key: string,
    rule: Readonly<{ window: number; max: number }>,
  ): Promise<Readonly<{ allowed: boolean; retryAfter: number | null }>>;
}
