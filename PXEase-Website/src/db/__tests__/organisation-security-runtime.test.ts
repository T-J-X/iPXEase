// @vitest-environment node

import { describe, expect, it, vi } from "vitest";
import type { SecurityAuditContext } from "../../lib/security/audit";
import type { RateLimitRequest } from "../../lib/security/rate-limit";
import type { Database } from "../client";
import {
  createOrganisationAtomicRateLimitStore,
  createOrganisationRateLimitSubjectResolver,
  createOrganisationSecurityAuditSink,
} from "../organisation-security";

vi.mock("server-only", () => ({}));
vi.mock("@/lib/security/rate-limit", () => import("../../lib/security/rate-limit"));

// oxlint-disable-next-line typescript/no-unnecessary-type-parameters -- reusable branded fixture boundary
function fixture<T>(value: unknown): T {
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- checked test fixture boundary
  return value as T;
}

function scriptedDatabase(
  selectResults: readonly (readonly unknown[])[] = [],
  returningResults: readonly (readonly unknown[])[] = [],
): Readonly<{
  database: Database;
  writes: unknown[];
  selectCount: () => number;
}> {
  const selections = [...selectResults];
  const returns = [...returningResults];
  const writes: unknown[] = [];
  let selects = 0;
  // oxlint-disable-next-line unicorn/consistent-function-scoping -- closure-local fluent DB double
  const builder = (result: readonly unknown[], capture?: (value: unknown) => void) => {
    const chain = new Proxy(
      {},
      {
        get(_target, property) {
          if (property === "then") {
            return (resolve: (value: readonly unknown[]) => unknown) => resolve(result);
          }
          return (value: unknown) => {
            if (property === "values" || property === "set") capture?.(value);
            return chain;
          };
        },
      },
    );
    return chain;
  };
  const tx = {
    select: () => {
      selects += 1;
      return builder(selections.shift() ?? []);
    },
    insert: () => builder(returns.shift() ?? [], (value) => writes.push(value)),
  };
  const database = {
    ...tx,
    transaction: async <Result>(callback: (value: typeof tx) => Promise<Result>) => callback(tx),
  };
  return {
    // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- deterministic Drizzle test double
    database: database as unknown as Database,
    writes,
    selectCount: () => selects,
  };
}

const HMAC_KEY = "ipxease-test-rate-limit-key-32-bytes-minimum";
const actor = Object.freeze({
  userId: "user-1",
  email: " Person@Example.Test ",
  activeOrganisationId: "organisation-1",
});

describe("organisation rate-limit subject derivation", () => {
  it("derives create subjects without retaining raw network or account values", async () => {
    const scripted = scriptedDatabase();
    const resolver = createOrganisationRateLimitSubjectResolver(scripted.database, {
      hmacKey: HMAC_KEY,
    });
    const subjects = await resolver.resolveSubjects({
      operation: "organisation.create",
      actor,
      networkAddress: " 198.51.100.12 ",
    });

    expect(subjects).toEqual({
      network: expect.stringMatching(/^h1_[A-Za-z0-9_-]{43}$/u),
      account: expect.stringMatching(/^h1_[A-Za-z0-9_-]{43}$/u),
      principal: expect.stringMatching(/^h1_[A-Za-z0-9_-]{43}$/u),
    });
    expect(JSON.stringify(subjects)).not.toContain("198.51.100.12");
    expect(JSON.stringify(subjects)).not.toContain("Person@Example.Test");
    expect(scripted.selectCount()).toBe(0);
  });

  it("uses normalized direct recipients and validates active organisation context", async () => {
    const scripted = scriptedDatabase();
    const resolver = createOrganisationRateLimitSubjectResolver(scripted.database, {
      hmacKey: HMAC_KEY,
    });
    const direct = await resolver.resolveSubjects({
      operation: "organisation.invitation.manage",
      actor,
      organisationId: "organisation-1",
      recipient: { kind: "address", address: " New.Member@Example.Test " },
    });
    const normalized = await resolver.resolveSubjects({
      operation: "organisation.invitation.manage",
      actor,
      organisationId: "organisation-1",
      recipient: { kind: "address", address: "new.member@example.test" },
    });
    expect(direct).toEqual(normalized);
    expect(direct).toHaveProperty("organisation");
    expect(direct).toHaveProperty("resource");
    expect(scripted.selectCount()).toBe(0);

    await expect(
      resolver.resolveSubjects({
        operation: "organisation.invitation.manage",
        actor: { ...actor, activeOrganisationId: "other" },
        organisationId: "organisation-1",
        recipient: { kind: "address", address: "new.member@example.test" },
      }),
    ).rejects.toThrow("Organisation context");
  });

  it("resolves an invitation recipient exactly once for invitation management", async () => {
    const scripted = scriptedDatabase([[{ address: "Member@Example.Test" }]]);
    const resolver = createOrganisationRateLimitSubjectResolver(scripted.database, {
      hmacKey: HMAC_KEY,
    });
    await expect(
      resolver.resolveSubjects({
        operation: "organisation.invitation.manage",
        actor,
        organisationId: "organisation-1",
        recipient: { kind: "invitation", invitationId: "invitation-1" },
      }),
    ).resolves.toMatchObject({
      principal: expect.stringMatching(/^h1_/u),
      organisation: expect.stringMatching(/^h1_/u),
      resource: expect.stringMatching(/^h1_/u),
    });
    expect(scripted.selectCount()).toBe(1);

    await expect(
      createOrganisationRateLimitSubjectResolver(scriptedDatabase([[]]).database, {
        hmacKey: HMAC_KEY,
      }).resolveSubjects({
        operation: "organisation.invitation.manage",
        actor,
        organisationId: "organisation-1",
        recipient: { kind: "invitation", invitationId: "unknown" },
      }),
    ).rejects.toThrow("Invitation is unavailable");
  });

  it.each([
    ["short secret", { hmacKey: "short" }, "HMAC key"],
    ["empty actor", { hmacKey: HMAC_KEY, actor: { ...actor, userId: "" } }, "Actor user ID"],
    [
      "bad email",
      { hmacKey: HMAC_KEY, actor: { ...actor, email: "not-an-address" } },
      "Recipient address",
    ],
    ["control network", { hmacKey: HMAC_KEY, networkAddress: "bad\nnetwork" }, "Network address"],
  ])("rejects %s", async (_label, testCase, message) => {
    const candidate = fixture<{
      hmacKey: string;
      actor?: typeof actor;
      networkAddress?: string;
    }>(testCase);
    if (candidate.hmacKey !== HMAC_KEY) {
      // oxlint-disable-next-line vitest/no-conditional-expect -- constructor-only invalid fixture case
      expect(() =>
        createOrganisationRateLimitSubjectResolver(scriptedDatabase().database, {
          hmacKey: candidate.hmacKey,
        }),
      ).toThrow(message);
      return;
    }
    const resolver = createOrganisationRateLimitSubjectResolver(scriptedDatabase().database, {
      hmacKey: HMAC_KEY,
    });
    await expect(
      resolver.resolveSubjects({
        operation: "organisation.create",
        actor: candidate.actor ?? actor,
        networkAddress: candidate.networkAddress ?? "198.51.100.12",
      }),
    ).rejects.toThrow(message);
  });
});

describe("organisation atomic rate-limit storage", () => {
  const requests: readonly RateLimitRequest[] = [
    {
      key: "h1_zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz",
      operation: "organisation.create",
      dimension: "principal",
      max: 3,
      windowSeconds: 60,
    },
    {
      key: "h1_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
      operation: "organisation.create",
      dimension: "network",
      max: 1,
      windowSeconds: 60,
    },
  ];

  it("locks counters in canonical order and returns results in caller order", async () => {
    const scripted = scriptedDatabase(
      [],
      [
        [{ count: 2, windowEndsAt: new Date("2026-08-29T12:01:00.000Z") }],
        [{ count: 1, windowEndsAt: new Date("2026-08-29T12:01:00.000Z") }],
      ],
    );
    const results = await createOrganisationAtomicRateLimitStore(
      scripted.database,
      () => new Date("2026-08-29T12:00:30.000Z"),
    ).consume(requests);

    expect(results).toEqual([
      {
        key: requests[0]?.key,
        allowed: true,
        remaining: 2,
        retryAfterSeconds: null,
      },
      {
        key: requests[1]?.key,
        allowed: false,
        remaining: 0,
        retryAfterSeconds: 30,
      },
    ]);
    expect(scripted.writes).toHaveLength(2);
    expect(scripted.writes[0]).toMatchObject({
      namespace: expect.stringContaining(":network:60:1"),
      keyDigest: expect.stringMatching(/^[0-9a-f]{64}$/u),
      count: 1,
    });
    expect(scripted.writes[1]).toMatchObject({
      namespace: expect.stringContaining(":principal:60:3"),
    });
  });

  it("rejects invalid clocks, policy values, and missing database returns", async () => {
    await expect(
      createOrganisationAtomicRateLimitStore(
        scriptedDatabase().database,
        () => new Date("invalid"),
      ).consume(requests),
    ).rejects.toThrow("clock");
    const invalidPolicies = [
      { ...requests[0]!, max: 0 },
      { ...requests[0]!, max: 1.5 },
      { ...requests[0]!, windowSeconds: 0 },
      { ...requests[0]!, windowSeconds: Number.MAX_SAFE_INTEGER + 1 },
    ];
    await Promise.all(
      invalidPolicies.map(async (invalid) =>
        expect(
          createOrganisationAtomicRateLimitStore(scriptedDatabase().database).consume([invalid]),
        ).rejects.toThrow("positive safe integers"),
      ),
    );
    await expect(
      createOrganisationAtomicRateLimitStore(
        scriptedDatabase([], [[]]).database,
        () => new Date("2026-08-29T12:00:30.000Z"),
      ).consume([requests[0]!]),
    ).rejects.toThrow("counter was not returned");
  });
});

describe("organisation security audit persistence", () => {
  const event = fixture<SecurityAuditContext>({
    eventId: "audit-event-1",
    requestId: "request-id-0001",
    event: "organisation.role_change",
    outcome: "denied",
    reason: "permission_denied",
    actorId: "user-1",
    organisationId: "organisation-1",
    targetType: "member",
    targetId: "member-1",
    networkKey: "h1_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
    authenticationMethod: "passkey",
    mfaSatisfied: true,
    freshAuthAgeSeconds: 12,
    occurredAt: "2026-08-29T12:00:00.000Z",
  });

  it("retains known foreign keys and all safe security context", async () => {
    const scripted = scriptedDatabase([[{ id: "user-1" }], [{ id: "organisation-1" }]]);
    await createOrganisationSecurityAuditSink(scripted.database).emit(event);
    expect(scripted.writes[0]).toMatchObject({
      sourceEventId: event.eventId,
      actorKind: "user",
      actorUserId: "user-1",
      actorOrganizationId: "organisation-1",
      actorComponent: null,
      targetType: "member",
      context: {
        contract: "ipxease.security-audit.v1",
        networkKey: event.networkKey,
        authenticationMethod: "passkey",
        mfaSatisfied: true,
        freshAuthAgeSeconds: 12,
      },
    });
  });

  it("digests unknown subjects and rejects malformed occurrence time", async () => {
    const scripted = scriptedDatabase([[], []]);
    await createOrganisationSecurityAuditSink(scripted.database).emit(event);
    expect(scripted.writes[0]).toMatchObject({
      actorKind: "system",
      actorUserId: null,
      actorOrganizationId: null,
      actorComponent: "organisation-security",
      context: {
        unknownActorDigest: expect.stringMatching(/^[0-9a-f]{64}$/u),
        unknownOrganisationDigest: expect.stringMatching(/^[0-9a-f]{64}$/u),
      },
    });
    expect(JSON.stringify(scripted.writes[0])).not.toContain("user-1");

    const { actorId: _actorId, organisationId: _organisationId, ...eventWithoutSubjects } = event;
    await expect(
      createOrganisationSecurityAuditSink(scriptedDatabase().database).emit({
        ...eventWithoutSubjects,
        occurredAt: "invalid",
      }),
    ).rejects.toThrow("occurrence time");
  });
});
