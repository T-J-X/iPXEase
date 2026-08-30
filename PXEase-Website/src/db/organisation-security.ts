import "server-only";

import { createHash, createHmac } from "node:crypto";
import { and, eq, sql } from "drizzle-orm";
import type { OrganisationRateLimitActorContext } from "../contracts/organisations";
import type { SecurityAuditContext, SecurityAuditSink } from "@/lib/security/audit";
import {
  asOpaqueRateLimitSubject,
  type AtomicRateLimitStore,
  type OpaqueRateLimitSubject,
  type RateLimitCounterResult,
  type RateLimitRequest,
  type RateLimitSubjects,
} from "@/lib/security/rate-limit";
import type { Database } from "./client";
import { invitation, organization, user } from "./schema/auth";
import { auditEvents, rateLimitBuckets } from "./schema/operations";

type DatabaseTransaction = Parameters<Parameters<Database["transaction"]>[0]>[0];

function digest(value: string): string {
  return createHash("sha256").update(value, "utf8").digest("hex");
}

function safeDate(value: string): Date {
  const parsed = new Date(value);
  if (!Number.isFinite(parsed.getTime())) {
    throw new TypeError("Audit occurrence time must be valid");
  }
  return parsed;
}

async function existingActorId(
  tx: DatabaseTransaction,
  actorId: string | undefined,
): Promise<string | null> {
  if (!actorId) return null;
  const rows = await tx.select({ id: user.id }).from(user).where(eq(user.id, actorId)).limit(1);
  return rows[0]?.id ?? null;
}

async function existingOrganisationId(
  tx: DatabaseTransaction,
  organisationId: string | undefined,
): Promise<string | null> {
  if (!organisationId) return null;
  const rows = await tx
    .select({ id: organization.id })
    .from(organization)
    .where(eq(organization.id, organisationId))
    .limit(1);
  return rows[0]?.id ?? null;
}

/** Persists W07 security events idempotently without retaining unknown raw subjects. */
export function createOrganisationSecurityAuditSink(database: Database): SecurityAuditSink {
  return Object.freeze({
    async emit(event: SecurityAuditContext): Promise<void> {
      await database.transaction(async (tx) => {
        const actorUserId = await existingActorId(tx, event.actorId);
        const actorOrganizationId = await existingOrganisationId(tx, event.organisationId);
        const context = {
          contract: "ipxease.security-audit.v1",
          ...(event.networkKey ? { networkKey: event.networkKey } : {}),
          ...(event.authenticationMethod
            ? { authenticationMethod: event.authenticationMethod }
            : {}),
          ...(event.mfaSatisfied === undefined ? {} : { mfaSatisfied: event.mfaSatisfied }),
          ...(event.freshAuthAgeSeconds === undefined
            ? {}
            : { freshAuthAgeSeconds: event.freshAuthAgeSeconds }),
          ...(event.actorId && !actorUserId ? { unknownActorDigest: digest(event.actorId) } : {}),
          ...(event.organisationId && !actorOrganizationId
            ? { unknownOrganisationDigest: digest(event.organisationId) }
            : {}),
        };
        await tx
          .insert(auditEvents)
          .values({
            sourceEventId: event.eventId,
            occurredAt: safeDate(event.occurredAt),
            requestId: event.requestId,
            actorKind: actorUserId ? "user" : "system",
            actorUserId,
            actorOrganizationId,
            actorComponent: actorUserId ? null : "organisation-security",
            action: event.event,
            targetType: event.targetType ?? "organisation",
            targetOpaqueId: event.targetId ?? null,
            outcome: event.outcome,
            reasonCode: event.reason,
            securityEventKind: event.event,
            context,
          })
          .onConflictDoNothing({ target: auditEvents.sourceEventId });
      });
    },
  });
}

interface PreparedRateLimitRequest {
  readonly index: number;
  readonly request: RateLimitRequest;
  readonly namespace: string;
  readonly keyDigest: string;
  readonly windowStartsAt: Date;
  readonly windowEndsAt: Date;
}

function prepareRateLimitRequest(
  request: RateLimitRequest,
  index: number,
  now: Date,
): PreparedRateLimitRequest {
  if (
    !Number.isSafeInteger(request.max) ||
    request.max < 1 ||
    !Number.isSafeInteger(request.windowSeconds) ||
    request.windowSeconds < 1
  ) {
    throw new TypeError("Rate-limit policy must use positive safe integers");
  }
  const windowMilliseconds = request.windowSeconds * 1_000;
  const windowStartMilliseconds =
    Math.floor(now.getTime() / windowMilliseconds) * windowMilliseconds;
  return {
    index,
    request,
    namespace: [
      "ipxease.rate-limit.v1",
      request.operation,
      request.dimension,
      request.windowSeconds,
      request.max,
    ].join(":"),
    keyDigest: digest(request.key),
    windowStartsAt: new Date(windowStartMilliseconds),
    windowEndsAt: new Date(windowStartMilliseconds + windowMilliseconds),
  };
}

/**
 * Atomically consumes every W07 counter in PostgreSQL. Only SHA-256 digests of
 * already-pseudonymous keys are persisted; input keys are returned in-memory.
 */
export function createOrganisationAtomicRateLimitStore(
  database: Database,
  clock: () => Date = () => new Date(),
): AtomicRateLimitStore {
  return Object.freeze({
    async consume(
      requests: readonly RateLimitRequest[],
    ): Promise<readonly RateLimitCounterResult[]> {
      const now = clock();
      if (!Number.isFinite(now.getTime())) {
        throw new TypeError("Rate-limit clock must return a valid date");
      }
      const prepared = requests
        .map((request, index) => prepareRateLimitRequest(request, index, now))
        .toSorted((left, right) =>
          `${left.namespace}:${left.keyDigest}`.localeCompare(
            `${right.namespace}:${right.keyDigest}`,
            "en",
          ),
        );
      return database.transaction(async (tx) => {
        const results: RateLimitCounterResult[] = Array.from({
          length: requests.length,
        });
        for (const item of prepared) {
          const blockedUntil = item.request.max < 1 ? item.windowEndsAt : null;
          // Sequential lock acquisition in canonical digest order prevents
          // distributed counter deadlocks inside this one atomic transaction.
          // oxlint-disable-next-line eslint/no-await-in-loop -- intentional transactional lock ordering
          const rows = await tx
            .insert(rateLimitBuckets)
            .values({
              namespace: item.namespace,
              keyDigest: item.keyDigest,
              count: 1,
              windowStartsAt: item.windowStartsAt,
              windowEndsAt: item.windowEndsAt,
              blockedUntil,
              updatedAt: now,
            })
            .onConflictDoUpdate({
              target: [
                rateLimitBuckets.namespace,
                rateLimitBuckets.keyDigest,
                rateLimitBuckets.windowStartsAt,
              ],
              set: {
                count: sql`least(${rateLimitBuckets.count} + 1, ${item.request.max + 1})`,
                blockedUntil: sql`case when ${rateLimitBuckets.count} + 1 > ${item.request.max} then ${item.windowEndsAt} else ${rateLimitBuckets.blockedUntil} end`,
                version: sql`${rateLimitBuckets.version} + 1`,
                updatedAt: now,
              },
            })
            .returning({
              count: rateLimitBuckets.count,
              windowEndsAt: rateLimitBuckets.windowEndsAt,
            });
          const row = rows[0];
          if (!row) throw new Error("Rate-limit counter was not returned");
          const allowed = row.count <= item.request.max;
          results[item.index] = {
            key: item.request.key,
            allowed,
            remaining: allowed ? Math.max(0, item.request.max - row.count) : 0,
            retryAfterSeconds: allowed
              ? null
              : Math.max(1, Math.ceil((row.windowEndsAt.getTime() - now.getTime()) / 1_000)),
          };
        }
        return Object.freeze(results);
      });
    },
  });
}

export type OrganisationInvitationRecipientReference =
  | Readonly<{ kind: "address"; address: string }>
  | Readonly<{ kind: "invitation"; invitationId: string }>;

export type OrganisationRateLimitSubjectRequest =
  | Readonly<{
      operation: "organisation.create";
      actor: OrganisationRateLimitActorContext;
      networkAddress: string;
    }>
  | Readonly<{
      operation: "organisation.invitation.manage";
      actor: OrganisationRateLimitActorContext;
      organisationId: string;
      recipient: OrganisationInvitationRecipientReference;
    }>
  | Readonly<{
      operation: "organisation.invitation.accept";
      actor: OrganisationRateLimitActorContext;
      networkAddress: string;
      invitationId: string;
    }>;

export interface OrganisationRateLimitSubjectResolverConfig {
  /** Validated server secret; must contain at least 32 UTF-8 bytes. */
  readonly hmacKey: string;
}

export interface OrganisationRateLimitSubjectResolver {
  resolveSubjects(request: OrganisationRateLimitSubjectRequest): Promise<RateLimitSubjects>;
}

function assertOpaqueReference(value: string, label: string): string {
  if (
    value.length < 1 ||
    value.length > 255 ||
    Array.from(value).some((character) => {
      const codePoint = character.codePointAt(0) ?? 0;
      return codePoint < 32 || codePoint === 127;
    })
  ) {
    throw new TypeError(`${label} is invalid`);
  }
  return value;
}

function normalizedAddress(value: string): string {
  const normalized = value.trim().toLocaleLowerCase("en-US");
  if (
    normalized.length < 3 ||
    normalized.length > 320 ||
    !normalized.includes("@") ||
    /[\r\n\0]/u.test(normalized)
  ) {
    throw new TypeError("Recipient address is invalid");
  }
  return normalized;
}

function subject(hmacKey: string, domain: string, value: string): OpaqueRateLimitSubject {
  const pseudonym = createHmac("sha256", hmacKey)
    .update(`ipxease-rate-limit-v1:${domain}\0`, "utf8")
    .update(value, "utf8")
    .digest("base64url");
  return asOpaqueRateLimitSubject(`h1_${pseudonym}`);
}

async function invitationRecipientAddress(
  database: Database,
  invitationId: string,
  organizationId?: string,
): Promise<string> {
  const conditions = [eq(invitation.id, invitationId)];
  if (organizationId) {
    conditions.push(eq(invitation.organizationId, organizationId));
  }
  const rows = await database
    .select({ address: invitation.email })
    .from(invitation)
    .where(and(...conditions))
    .limit(1);
  const row = rows[0];
  if (!row) throw new Error("Invitation is unavailable");
  return normalizedAddress(row.address);
}

/** Resolves only keyed pseudonyms and never returns or logs raw account data. */
export function createOrganisationRateLimitSubjectResolver(
  database: Database,
  config: OrganisationRateLimitSubjectResolverConfig,
): OrganisationRateLimitSubjectResolver {
  if (Buffer.byteLength(config.hmacKey, "utf8") < 32) {
    throw new TypeError("Rate-limit HMAC key must contain at least 32 bytes");
  }
  const hmacKey = config.hmacKey;
  return Object.freeze({
    async resolveSubjects(
      request: OrganisationRateLimitSubjectRequest,
    ): Promise<RateLimitSubjects> {
      const principal = subject(
        hmacKey,
        "principal",
        assertOpaqueReference(request.actor.userId, "Actor user ID"),
      );
      const account = subject(hmacKey, "account", normalizedAddress(request.actor.email));
      if (request.operation === "organisation.create") {
        return Object.freeze({
          network: subject(
            hmacKey,
            "network",
            assertOpaqueReference(request.networkAddress.trim(), "Network address"),
          ),
          account,
          principal,
        });
      }
      if (request.operation === "organisation.invitation.manage") {
        if (request.actor.activeOrganisationId !== request.organisationId) {
          throw new Error("Organisation context is unavailable");
        }
        const organisationId = assertOpaqueReference(request.organisationId, "Organisation ID");
        const recipientAddress =
          request.recipient.kind === "address"
            ? normalizedAddress(request.recipient.address)
            : await invitationRecipientAddress(
                database,
                assertOpaqueReference(request.recipient.invitationId, "Invitation ID"),
                organisationId,
              );
        return Object.freeze({
          principal,
          organisation: subject(hmacKey, "organisation", organisationId),
          resource: subject(hmacKey, "invitation-recipient", recipientAddress),
        });
      }
      // Acceptance is metered before any invitation lookup. A reference-bound
      // resource subject keeps valid, expired, replayed, and unknown IDs on the
      // same path while the locked acceptance transaction remains authoritative.
      const invitationId = assertOpaqueReference(request.invitationId, "Invitation ID");
      return Object.freeze({
        network: subject(
          hmacKey,
          "network",
          assertOpaqueReference(request.networkAddress.trim(), "Network address"),
        ),
        account,
        resource: subject(hmacKey, "invitation-reference", invitationId),
      });
    },
  });
}
