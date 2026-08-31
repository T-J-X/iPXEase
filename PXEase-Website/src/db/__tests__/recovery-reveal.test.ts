// @vitest-environment node

import { getTableName, type Table } from "drizzle-orm";
import { describe, expect, it, vi } from "vitest";
import type { AuditEvent } from "../../contracts/audit";
import type {
  ClaimRecoveryRevealOperationCommand,
  CompleteRecoveryRevealOperationCommand,
  CreateRecoveryRevealOperationCommand,
  FailExpiredRecoveryRevealOperationCommand,
  GetRecoveryRevealOperationStatusQuery,
} from "../../contracts/gateways/auth-state";
import {
  RECOVERY_REVEAL_LEASE_MAX_SECONDS,
  RECOVERY_REVEAL_PURPOSES,
  RECOVERY_REVEAL_STATES,
} from "../../contracts/gateways/auth-state";
import type { Database } from "../client";
import {
  createRecoveryRevealOperationRepository,
  type RecoveryRevealDatabaseTransaction,
  type RecoveryRevealTransactionMutations,
} from "../recovery-reveal";

vi.mock("server-only", () => ({}));

interface RecordedWrite {
  readonly operation: "insert" | "update";
  readonly table: string;
  values?: unknown;
}

// oxlint-disable-next-line typescript/no-unnecessary-type-parameters -- reusable branded fixture boundary
function fixture<T>(value: unknown): T {
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- checked test fixture boundary
  return value as T;
}

function scriptedDatabase(
  selectResults: readonly (readonly unknown[])[] = [],
  writeResults: readonly (readonly unknown[])[] = [],
): Readonly<{
  database: Database;
  transaction: RecoveryRevealDatabaseTransaction;
  executions: unknown[];
  writes: RecordedWrite[];
}> {
  const selections = [...selectResults];
  const returns = [...writeResults];
  const writes: RecordedWrite[] = [];
  const executions: unknown[] = [];
  // oxlint-disable-next-line unicorn/consistent-function-scoping -- closure-local fluent DB double
  const builder = (result: readonly unknown[], write?: RecordedWrite) => {
    const chain = new Proxy(
      {},
      {
        get(_target, property) {
          if (property === "then") {
            return (resolve: (value: readonly unknown[]) => unknown) => resolve(result);
          }
          return (value: unknown) => {
            if ((property === "values" || property === "set") && write) write.values = value;
            return chain;
          };
        },
      },
    );
    return chain;
  };
  const write = (operation: RecordedWrite["operation"], table: Table) => {
    const record: RecordedWrite = { operation, table: getTableName(table) };
    writes.push(record);
    return builder(returns.shift() ?? [], record);
  };
  const transaction = {
    execute: async (query: unknown) => {
      executions.push(query);
      return [];
    },
    select: () => builder(selections.shift() ?? []),
    insert: (table: Table) => write("insert", table),
    update: (table: Table) => write("update", table),
  };
  const database = {
    ...transaction,
    transaction: async <Result>(callback: (value: typeof transaction) => Promise<Result>) =>
      callback(transaction),
  };
  return {
    // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- deterministic Drizzle test double
    database: database as unknown as Database,
    // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- same transaction object identity
    transaction: transaction as unknown as RecoveryRevealDatabaseTransaction,
    executions,
    writes,
  };
}

function boundaryDatabase(): Readonly<{
  database: Database;
  state: () => string;
}> {
  const operation: Record<string, unknown> = {
    id: "018f0000-0000-7000-8000-000000000701",
    state: "pending",
    version: 1n,
    leaseExpiresAt: new Date("2026-08-29T12:00:20.000Z"),
  };
  type Operation = "insert" | "select" | "update";
  const builder = (operationKind: Operation, initialTable?: Table) => {
    let tableName = initialTable ? getTableName(initialTable) : undefined;
    let values: Record<string, unknown> = {};
    const execute = (): readonly unknown[] => {
      if (operationKind === "select") {
        if (tableName === "auth_recovery_reveal_operations") return [{ ...operation }];
        if (tableName === "auth_ceremonies") {
          return [{ id: "018f0000-0000-7000-8000-000000000702" }];
        }
        return [];
      }
      if (operationKind === "update" && tableName === "auth_recovery_reveal_operations") {
        for (const [key, value] of Object.entries(values)) {
          operation[key] = key === "version" ? fixture<bigint>(operation.version) + 1n : value;
        }
        return [{ id: operation.id, version: operation.version }];
      }
      return [];
    };
    const chain = new Proxy(
      {},
      {
        get(_target, property) {
          if (property === "then") {
            return (resolve: (value: readonly unknown[]) => unknown) => resolve(execute());
          }
          return (value: unknown) => {
            if (property === "from") tableName = getTableName(fixture<Table>(value));
            if (property === "set" || property === "values") {
              values = fixture<Record<string, unknown>>(value);
            }
            return chain;
          };
        },
      },
    );
    return chain;
  };
  const transaction = {
    select: () => builder("select"),
    insert: (table: Table) => builder("insert", table),
    update: (table: Table) => builder("update", table),
  };
  const database = {
    ...transaction,
    transaction: async <Result>(callback: (value: typeof transaction) => Promise<Result>) =>
      callback(transaction),
  };
  return {
    // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- stateful lock-order DB double
    database: database as unknown as Database,
    state: () => fixture<string>(operation.state),
  };
}

const DIGEST = "a".repeat(64);
const SECRET_DIGEST = "b".repeat(64);
const CREATED_AT = "2026-08-29T12:00:00.000Z";
const EXPIRES_AT = "2026-08-29T12:05:00.000Z";
const CLAIMED_AT = "2026-08-29T12:00:10.000Z";
const LEASE_EXPIRES_AT = "2026-08-29T12:00:30.000Z";
const createCommand = fixture<CreateRecoveryRevealOperationCommand>({
  operationId: "018f0000-0000-7000-8000-000000000701",
  operationReferenceDigest: DIGEST,
  userId: "user-1",
  sessionId: "session-1",
  purpose: "rotation",
  ceremonyId: "018f0000-0000-7000-8000-000000000702",
  ceremonySecretDigest: SECRET_DIGEST,
  createdAt: CREATED_AT,
  expiresAt: EXPIRES_AT,
  requestId: "018f0000-0000-7000-8000-000000000703",
});
const auditEvent = fixture<AuditEvent>({
  id: "018f0000-0000-7000-8000-000000000704",
  occurredAt: "2026-08-29T12:00:20.000Z",
  requestId: createCommand.requestId,
  actor: { kind: "user", userId: createCommand.userId, sessionId: createCommand.sessionId },
  action: "auth.recovery_codes.revealed",
  target: { type: "account" },
  outcome: "succeeded",
});

function mutations(): Readonly<{
  port: RecoveryRevealTransactionMutations;
  totp: ReturnType<typeof vi.fn>;
  rotation: ReturnType<typeof vi.fn>;
}> {
  const totp = vi.fn<(transaction: unknown, context: unknown) => Promise<void>>(
    async () => undefined,
  );
  const rotation = vi.fn<(transaction: unknown, context: unknown) => Promise<void>>(
    async () => undefined,
  );
  return {
    port: { consumeTotpEnrolment: totp, rotateRecoveryCodes: rotation },
    totp,
    rotation,
  };
}

describe("recovery reveal contract and repository", () => {
  it("freezes the vocabulary and creates a secret-free ceremony operation atomically", async () => {
    expect(RECOVERY_REVEAL_PURPOSES).toEqual(["totp_enrolment", "rotation"]);
    expect(RECOVERY_REVEAL_STATES).toEqual(["not_started", "pending", "completed", "failed"]);
    expect(RECOVERY_REVEAL_LEASE_MAX_SECONDS).toBe(30);

    const scripted = scriptedDatabase([[]]);
    await expect(
      createRecoveryRevealOperationRepository(
        scripted.database,
        mutations().port,
      ).createWithCeremony(createCommand),
    ).resolves.toEqual({
      disposition: "created",
      operationId: createCommand.operationId,
      version: 0n,
    });
    expect(scripted.writes.map((write) => `${write.operation}:${write.table}`)).toEqual([
      "insert:auth_ceremonies",
      "insert:auth_recovery_reveal_operations",
    ]);
    expect(scripted.executions).toHaveLength(2);
    expect(scripted.writes[0]?.values).toMatchObject({
      purpose: "recovery_reveal",
      secretDigest: SECRET_DIGEST,
    });
    expect(scripted.writes[1]?.values).toMatchObject({
      operationReferenceDigest: DIGEST,
      state: "not_started",
    });
    expect(JSON.stringify(scripted.writes)).not.toMatch(/rawOperationReference|recoveryCode/u);
  });

  it("replays only an exactly bound create operation", async () => {
    const existing = {
      id: createCommand.operationId,
      operationReferenceDigest: createCommand.operationReferenceDigest,
      ceremonySecretDigest: createCommand.ceremonySecretDigest,
      userId: createCommand.userId,
      sessionId: createCommand.sessionId,
      purpose: createCommand.purpose,
      ceremonyId: createCommand.ceremonyId,
      version: 2n,
    };
    await expect(
      createRecoveryRevealOperationRepository(
        scriptedDatabase([[existing]]).database,
        mutations().port,
      ).createWithCeremony(createCommand),
    ).resolves.toEqual({
      disposition: "duplicate",
      operationId: createCommand.operationId,
      version: 2n,
    });
    await expect(
      createRecoveryRevealOperationRepository(
        scriptedDatabase([[{ ...existing, sessionId: "other-session" }]]).database,
        mutations().port,
      ).createWithCeremony(createCommand),
    ).resolves.toEqual({ disposition: "binding_conflict" });
    await expect(
      createRecoveryRevealOperationRepository(
        scriptedDatabase([[existing]]).database,
        mutations().port,
      ).createWithCeremony(
        fixture<CreateRecoveryRevealOperationCommand>({
          ...createCommand,
          ceremonySecretDigest: "c".repeat(64),
        }),
      ),
    ).resolves.toEqual({ disposition: "binding_conflict" });
  });

  it.each([
    [{ ...createCommand, operationReferenceDigest: "not-a-digest" }, "Operation reference"],
    [{ ...createCommand, ceremonySecretDigest: "not-a-digest" }, "Ceremony secret"],
    [{ ...createCommand, createdAt: "not-a-date" }, "createdAt"],
    [{ ...createCommand, expiresAt: CREATED_AT }, "expiresAt must be after createdAt"],
  ] as const)("rejects invalid create input before persistence", async (input, message) => {
    const scripted = scriptedDatabase();
    await expect(
      createRecoveryRevealOperationRepository(
        scripted.database,
        mutations().port,
      ).createWithCeremony(fixture<CreateRecoveryRevealOperationCommand>(input)),
    ).rejects.toThrow(message);
    expect(scripted.writes).toEqual([]);
  });

  it("claims not_started exactly once with a bounded lease and CAS version", async () => {
    const operation = {
      id: createCommand.operationId,
      purpose: createCommand.purpose,
      ceremonyId: createCommand.ceremonyId,
      state: "not_started",
      version: 0n,
      expiresAt: new Date(EXPIRES_AT),
    };
    const scripted = scriptedDatabase([[operation]], [[{ version: 1n }]]);
    const command = fixture<ClaimRecoveryRevealOperationCommand>({
      operationReferenceDigest: DIGEST,
      userId: createCommand.userId,
      sessionId: createCommand.sessionId,
      claimedAt: CLAIMED_AT,
      leaseExpiresAt: LEASE_EXPIRES_AT,
      requestId: createCommand.requestId,
      expectedVersion: 0n,
    });
    await expect(
      createRecoveryRevealOperationRepository(scripted.database, mutations().port).claim(command),
    ).resolves.toMatchObject({ disposition: "acquired", resultingVersion: 1n });
    expect(scripted.writes[0]?.values).toMatchObject({
      state: "pending",
      startedAt: new Date(CLAIMED_AT),
      leaseExpiresAt: new Date(LEASE_EXPIRES_AT),
    });
  });

  it.each([
    [undefined, "not_found"],
    [
      { state: "not_started", version: 0n, expiresAt: new Date("2026-08-29T12:00:20.000Z") },
      "expired",
    ],
    [{ state: "not_started", version: 9n, expiresAt: new Date(EXPIRES_AT) }, "version_conflict"],
    [{ state: "not_started", version: 0n, expiresAt: new Date(CLAIMED_AT) }, "expired"],
    [{ state: "failed", version: 0n, expiresAt: new Date(EXPIRES_AT) }, "failed"],
    [{ state: "pending", version: 0n, expiresAt: new Date(EXPIRES_AT) }, "busy"],
  ] as const)("returns %s claim disposition without mutation", async (partial, disposition) => {
    const row = partial
      ? {
          id: createCommand.operationId,
          purpose: createCommand.purpose,
          ceremonyId: createCommand.ceremonyId,
          ...partial,
        }
      : undefined;
    const scripted = scriptedDatabase([row ? [row] : []]);
    await expect(
      createRecoveryRevealOperationRepository(scripted.database, mutations().port).claim(
        fixture<ClaimRecoveryRevealOperationCommand>({
          operationReferenceDigest: DIGEST,
          userId: createCommand.userId,
          sessionId: createCommand.sessionId,
          claimedAt: CLAIMED_AT,
          leaseExpiresAt: LEASE_EXPIRES_AT,
          requestId: createCommand.requestId,
          expectedVersion: 0n,
        }),
      ),
    ).resolves.toEqual({ disposition });
    expect(scripted.writes).toEqual([]);
  });

  it.each([
    [{ operationReferenceDigest: "not-a-digest" }, "Operation reference"],
    [{ claimedAt: "not-a-date" }, "claimedAt"],
    [{ leaseExpiresAt: "not-a-date" }, "leaseExpiresAt"],
    [{ leaseExpiresAt: CLAIMED_AT }, "must be positive"],
    [{ leaseExpiresAt: "2026-08-29T12:00:41.000Z" }, "no more than 30 seconds"],
  ] as const)("rejects invalid claim timing or identity", async (change, message) => {
    await expect(
      createRecoveryRevealOperationRepository(scriptedDatabase().database, mutations().port).claim(
        fixture<ClaimRecoveryRevealOperationCommand>({
          operationReferenceDigest: DIGEST,
          userId: createCommand.userId,
          sessionId: createCommand.sessionId,
          claimedAt: CLAIMED_AT,
          leaseExpiresAt: LEASE_EXPIRES_AT,
          requestId: createCommand.requestId,
          expectedVersion: 0n,
          ...change,
        }),
      ),
    ).rejects.toThrow(message);
  });

  it.each(["rotation", "totp_enrolment"] as const)(
    "commits %s mutation, ceremony, completed state, and audit on one transaction",
    async (purpose) => {
      const scripted = scriptedDatabase(
        [
          [
            {
              id: createCommand.operationId,
              state: "pending",
              version: 1n,
              leaseExpiresAt: new Date(LEASE_EXPIRES_AT),
            },
          ],
          [{ id: createCommand.ceremonyId }],
        ],
        [[{ version: 2n }], [{ id: createCommand.ceremonyId }], []],
      );
      const mutation = mutations();
      const command = fixture<CompleteRecoveryRevealOperationCommand>({
        operationId: createCommand.operationId,
        operationReferenceDigest: DIGEST,
        userId: createCommand.userId,
        sessionId: createCommand.sessionId,
        purpose,
        ceremonyId: createCommand.ceremonyId,
        completedAt: "2026-08-29T12:00:20.000Z",
        requestId: createCommand.requestId,
        expectedVersion: 1n,
        auditEvent,
      });
      await expect(
        createRecoveryRevealOperationRepository(scripted.database, mutation.port).complete(command),
      ).resolves.toEqual({ disposition: "completed", resultingVersion: 2n });
      const selectedMutation = purpose === "rotation" ? mutation.rotation : mutation.totp;
      expect(selectedMutation).toHaveBeenCalledWith(scripted.transaction, expect.any(Object));
      expect(scripted.writes.map((write) => `${write.operation}:${write.table}`)).toEqual([
        "update:auth_recovery_reveal_operations",
        "update:auth_ceremonies",
        "insert:audit_events",
      ]);
    },
  );

  it("propagates a transaction-bound rotation failure before ceremony and audit writes", async () => {
    const scripted = scriptedDatabase(
      [
        [
          {
            id: createCommand.operationId,
            state: "pending",
            version: 1n,
            leaseExpiresAt: new Date(LEASE_EXPIRES_AT),
          },
        ],
        [{ id: createCommand.ceremonyId }],
      ],
      [[{ version: 2n }]],
    );
    const mutation = mutations();
    mutation.rotation.mockRejectedValueOnce(new Error("rotation failed"));
    await expect(
      createRecoveryRevealOperationRepository(scripted.database, mutation.port).complete(
        fixture<CompleteRecoveryRevealOperationCommand>({
          operationId: createCommand.operationId,
          operationReferenceDigest: DIGEST,
          userId: createCommand.userId,
          sessionId: createCommand.sessionId,
          purpose: "rotation",
          ceremonyId: createCommand.ceremonyId,
          completedAt: "2026-08-29T12:00:20.000Z",
          requestId: createCommand.requestId,
          expectedVersion: 1n,
          auditEvent,
        }),
      ),
    ).rejects.toThrow("rotation failed");
    expect(scripted.writes.map((write) => `${write.operation}:${write.table}`)).toEqual([
      "update:auth_recovery_reveal_operations",
    ]);
  });

  it.each([
    [[], [], "not_found"],
    [
      [
        {
          id: createCommand.operationId,
          state: "pending",
          version: 9n,
          leaseExpiresAt: new Date(LEASE_EXPIRES_AT),
        },
      ],
      [],
      "version_conflict",
    ],
    [
      [{ id: createCommand.operationId, state: "not_started", version: 1n, leaseExpiresAt: null }],
      [],
      "state_conflict",
    ],
    [
      [
        {
          id: createCommand.operationId,
          state: "pending",
          version: 1n,
          leaseExpiresAt: new Date(CLAIMED_AT),
        },
      ],
      [],
      "lease_expired",
    ],
    [
      [
        {
          id: createCommand.operationId,
          state: "pending",
          version: 1n,
          leaseExpiresAt: new Date("2026-08-29T12:00:20.000Z"),
        },
      ],
      [],
      "lease_expired",
    ],
    [
      [
        {
          id: createCommand.operationId,
          state: "pending",
          version: 1n,
          leaseExpiresAt: new Date(LEASE_EXPIRES_AT),
        },
      ],
      [],
      "state_conflict",
    ],
  ] as const)(
    "fails closed with %s completion state",
    async (operationRows, ceremonyRows, disposition) => {
      const scripted = scriptedDatabase([operationRows, ceremonyRows]);
      await expect(
        createRecoveryRevealOperationRepository(scripted.database, mutations().port).complete(
          fixture<CompleteRecoveryRevealOperationCommand>({
            operationId: createCommand.operationId,
            operationReferenceDigest: DIGEST,
            userId: createCommand.userId,
            sessionId: createCommand.sessionId,
            purpose: "rotation",
            ceremonyId: createCommand.ceremonyId,
            completedAt: "2026-08-29T12:00:20.000Z",
            requestId: createCommand.requestId,
            expectedVersion: 1n,
            auditEvent,
          }),
        ),
      ).resolves.toEqual({ disposition });
      expect(scripted.writes).toEqual([]);
    },
  );

  it.each([
    ["completion_lock_first", "lease_expired"],
    ["expiry_lock_first", "version_conflict"],
  ] as const)(
    "never commits the one-time mutation at lease equality when %s",
    async (lockOrder, expectedCompletionDisposition) => {
      const boundary = boundaryDatabase();
      const mutation = mutations();
      const repository = createRecoveryRevealOperationRepository(boundary.database, mutation.port);
      const completion = fixture<CompleteRecoveryRevealOperationCommand>({
        operationId: createCommand.operationId,
        operationReferenceDigest: DIGEST,
        userId: createCommand.userId,
        sessionId: createCommand.sessionId,
        purpose: "rotation",
        ceremonyId: createCommand.ceremonyId,
        completedAt: "2026-08-29T12:00:20.000Z",
        requestId: createCommand.requestId,
        expectedVersion: 1n,
        auditEvent,
      });
      const expiry = fixture<FailExpiredRecoveryRevealOperationCommand>({
        operationId: createCommand.operationId,
        operationReferenceDigest: DIGEST,
        userId: createCommand.userId,
        sessionId: createCommand.sessionId,
        failedAt: "2026-08-29T12:00:20.000Z",
        requestId: createCommand.requestId,
        expectedVersion: 1n,
      });

      let completionResult: Awaited<ReturnType<typeof repository.complete>>;
      let expiryResult: boolean;
      if (lockOrder === "completion_lock_first") {
        completionResult = await repository.complete(completion);
        expiryResult = await repository.failExpiredPending(expiry);
      } else {
        expiryResult = await repository.failExpiredPending(expiry);
        completionResult = await repository.complete(completion);
      }
      expect(completionResult).toEqual({ disposition: expectedCompletionDisposition });
      expect(expiryResult).toBe(true);
      expect(boundary.state()).toBe("failed");
      expect(mutation.rotation).not.toHaveBeenCalled();
      expect(mutation.totp).not.toHaveBeenCalled();
    },
  );

  it.each([
    ["not_started", new Date(EXPIRES_AT), "not_started"],
    ["pending", new Date(EXPIRES_AT), "pending"],
    ["completed", new Date(EXPIRES_AT), "completed_secret_lost"],
    ["failed", new Date(EXPIRES_AT), "failed"],
    ["not_started", new Date("2026-08-29T11:59:00.000Z"), "expired"],
  ] as const)("maps internal %s to public %s status", async (state, expiresAt, status) => {
    const query = fixture<GetRecoveryRevealOperationStatusQuery>({
      operationReferenceDigest: DIGEST,
      userId: createCommand.userId,
      sessionId: createCommand.sessionId,
      observedAt: CREATED_AT,
    });
    await expect(
      createRecoveryRevealOperationRepository(
        scriptedDatabase([[{ state, purpose: "rotation", expiresAt, version: 2n }]]).database,
        mutations().port,
      ).getStatus(query),
    ).resolves.toMatchObject({ status });
  });

  it("fails an expired pending lease only after its locked state check", async () => {
    const operation = {
      id: createCommand.operationId,
      state: "pending",
      version: 1n,
      leaseExpiresAt: new Date(LEASE_EXPIRES_AT),
    };
    const command = fixture<FailExpiredRecoveryRevealOperationCommand>({
      operationId: createCommand.operationId,
      operationReferenceDigest: DIGEST,
      userId: createCommand.userId,
      sessionId: createCommand.sessionId,
      failedAt: "2026-08-29T12:00:31.000Z",
      requestId: createCommand.requestId,
      expectedVersion: 1n,
    });
    const scripted = scriptedDatabase([[operation]], [[{ id: createCommand.operationId }]]);
    await expect(
      createRecoveryRevealOperationRepository(
        scripted.database,
        mutations().port,
      ).failExpiredPending(command),
    ).resolves.toBe(true);
    expect(scripted.writes[0]?.values).toMatchObject({
      state: "failed",
      leaseExpiresAt: null,
    });
    await expect(
      createRecoveryRevealOperationRepository(
        scriptedDatabase([[{ ...operation, state: "completed" }]]).database,
        mutations().port,
      ).failExpiredPending(command),
    ).resolves.toBe(false);
  });
});
