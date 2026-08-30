/* oxlint-disable typescript/no-unsafe-type-assertion -- canonical branded command doubles stay inside this transaction-bound unit test */
import assert from "node:assert/strict";
import { beforeEach, describe, test, vi } from "vitest";

import type {
  ClaimRecoveryRevealOperationCommand,
  ClaimRecoveryRevealOperationResult,
  CompleteRecoveryRevealOperationCommand,
  CompleteRecoveryRevealOperationResult,
  CreateRecoveryRevealOperationCommand,
  CreateRecoveryRevealOperationResult,
  FailExpiredRecoveryRevealOperationCommand,
  GetRecoveryRevealOperationStatusQuery,
  RecoveryRevealOperationStatusDto,
} from "@/contracts/gateways/auth-state";
import type { RecoveryRevealTransactionMutations } from "@/db/recovery-reveal";

import {
  COVERAGE_CODES,
  COVERAGE_NOW,
  COVERAGE_REQUEST_ID,
} from "../__fixtures__/application-coverage-harness";

const state = vi.hoisted(() => ({
  repository: {
    createWithCeremony:
      vi.fn<
        (
          command: CreateRecoveryRevealOperationCommand,
        ) => Promise<CreateRecoveryRevealOperationResult>
      >(),
    claim:
      vi.fn<
        (
          command: ClaimRecoveryRevealOperationCommand,
        ) => Promise<ClaimRecoveryRevealOperationResult>
      >(),
    complete:
      vi.fn<
        (
          command: CompleteRecoveryRevealOperationCommand,
          mutations: RecoveryRevealTransactionMutations,
        ) => Promise<CompleteRecoveryRevealOperationResult>
      >(),
    getStatus:
      vi.fn<
        (query: GetRecoveryRevealOperationStatusQuery) => Promise<RecoveryRevealOperationStatusDto>
      >(),
    failExpiredPending:
      vi.fn<(command: FailExpiredRecoveryRevealOperationCommand) => Promise<boolean>>(),
  },
}));

vi.mock("server-only", () => ({}));
vi.mock("@/db/recovery-reveal", () => ({
  createRecoveryRevealOperationRepository(
    _database: unknown,
    mutations: RecoveryRevealTransactionMutations,
  ) {
    return {
      createWithCeremony: state.repository.createWithCeremony,
      claim: state.repository.claim,
      complete: (command: CompleteRecoveryRevealOperationCommand) =>
        state.repository.complete(command, mutations),
      getStatus: state.repository.getStatus,
      failExpiredPending: state.repository.failExpiredPending,
    };
  },
}));

import {
  createRecoveryRevealCommandFactory,
  createTransactionBoundRecoveryRevealCoordinator,
  type RecoveryRevealCommandFactory,
} from "../server/recovery-reveal-coordinator";

const OPERATION_REFERENCE = "operation_reference_abcdefghijklmnopqrstuvwxyz123456";

function commands(): RecoveryRevealCommandFactory {
  return {
    async create() {
      return {
        operationReference: OPERATION_REFERENCE,
        command: { operationId: "operation_1" } as never,
      };
    },
    async status() {
      return { operationReferenceDigest: "a".repeat(64) } as never;
    },
    async claim(input) {
      return {
        operationReferenceDigest: "a".repeat(64),
        expectedVersion: input.expectedVersion,
      } as never;
    },
    async complete(input) {
      return {
        operationId: input.claim.operationId,
        operationReferenceDigest: "a".repeat(64),
        userId: input.userId,
        sessionId: input.sessionId,
        purpose: input.claim.purpose,
        ceremonyId: input.claim.ceremonyId,
        completedAt: COVERAGE_NOW.toISOString(),
        requestId: input.requestId,
        expectedVersion: input.claim.resultingVersion,
        auditEvent: {},
      } as never;
    },
    async failExpired() {
      return { operationId: "operation_1" } as never;
    },
  };
}

function createCoordinator() {
  const seenTransactions: unknown[] = [];
  const coordinator = createTransactionBoundRecoveryRevealCoordinator({
    database: {} as never,
    commands: commands(),
    mutations: {
      async consumeTotpEnrolment(transaction) {
        seenTransactions.push(transaction);
        return COVERAGE_CODES;
      },
      async rotateRecoveryCodes(transaction) {
        seenTransactions.push(transaction);
        return COVERAGE_CODES;
      },
    },
  });
  return { coordinator, seenTransactions };
}

function attempt(
  coordinator: ReturnType<typeof createCoordinator>["coordinator"],
  purpose: "totp_enrolment" | "rotation" = "rotation",
) {
  return coordinator.claimAndComplete({
    operationReference: OPERATION_REFERENCE,
    purpose,
    userId: "user_1",
    sessionId: "session_1",
    requestId: COVERAGE_REQUEST_ID,
    now: COVERAGE_NOW,
  });
}

beforeEach(() => {
  for (const method of Object.values(state.repository)) method.mockReset();
  state.repository.createWithCeremony.mockResolvedValue({
    disposition: "created",
    operationId: "operation_1",
    version: 0n,
  } as never);
  state.repository.getStatus.mockResolvedValue({
    status: "not_started",
    purpose: "rotation",
    expiresAt: "2026-08-29T12:15:00.000Z",
    version: 0n,
  } as never);
  state.repository.claim.mockResolvedValue({
    disposition: "acquired",
    operationId: "operation_1",
    purpose: "rotation",
    ceremonyId: "ceremony_1",
    resultingVersion: 1n,
  } as never);
  state.repository.complete.mockImplementation(
    async (
      command: CompleteRecoveryRevealOperationCommand,
      mutations: RecoveryRevealTransactionMutations,
    ) => {
      const transaction = Object.freeze({
        identity: "w05-drizzle-transaction",
      });
      if (command.purpose === "rotation") {
        await mutations.rotateRecoveryCodes(transaction as never, {} as never);
      } else {
        await mutations.consumeTotpEnrolment(transaction as never, {} as never);
      }
      return { disposition: "completed", resultingVersion: 2n };
    },
  );
});

describe("transaction-bound recovery reveal coordinator", () => {
  test("builds digest-only W05 commands from validated server bindings", async () => {
    let sequence = 0;
    const ids = {
      uuid() {
        sequence += 1;
        return `018f0000-0000-7000-8000-${sequence.toString(16).padStart(12, "0")}`;
      },
      auditEventId() {
        return "018f0000-0000-7000-8000-000000000099";
      },
    } as never;
    const factory = createRecoveryRevealCommandFactory(ids);
    const created = await factory.create({
      purpose: "rotation",
      userId: "user_1",
      sessionId: "session_1",
      requestId: COVERAGE_REQUEST_ID,
      now: COVERAGE_NOW,
      expiresAt: new Date(COVERAGE_NOW.getTime() + 60_000),
    });
    const status = await factory.status({
      operationReference: created.operationReference,
      userId: "user_1",
      sessionId: "session_1",
      now: COVERAGE_NOW,
    });

    assert.match(created.operationReference, /^[A-Za-z0-9_-]{43}$/u);
    assert.match(created.command.operationReferenceDigest, /^[0-9a-f]{64}$/u);
    assert.match(created.command.ceremonySecretDigest, /^[0-9a-f]{64}$/u);
    assert.equal(status.operationReferenceDigest, created.command.operationReferenceDigest);
    assert.equal(
      JSON.stringify(created.command).includes(created.operationReference),
      false,
      "the raw operation reference must not enter the persistence command",
    );

    const claim = await factory.claim({
      operationReference: created.operationReference,
      userId: "user_1",
      sessionId: "session_1",
      requestId: COVERAGE_REQUEST_ID,
      now: COVERAGE_NOW,
      leaseExpiresAt: new Date(COVERAGE_NOW.getTime() + 25_000),
      expectedVersion: 0n,
    });
    const acquired = {
      disposition: "acquired",
      operationId: created.command.operationId,
      purpose: "rotation",
      ceremonyId: created.command.ceremonyId,
      resultingVersion: 1n,
    } as never;
    const complete = await factory.complete({
      operationReference: created.operationReference,
      userId: "user_1",
      sessionId: "session_1",
      requestId: COVERAGE_REQUEST_ID,
      now: COVERAGE_NOW,
      claim: acquired,
    });
    const failed = await factory.failExpired({
      operationReference: created.operationReference,
      userId: "user_1",
      sessionId: "session_1",
      requestId: COVERAGE_REQUEST_ID,
      failedAt: COVERAGE_NOW,
      claim: acquired,
    });
    assert.equal(claim.expectedVersion, 0n);
    assert.equal(complete.auditEvent.securityEventKind, "recovery_codes_regenerated");
    assert.equal(failed.expectedVersion, 1n);
    const totpComplete = await factory.complete({
      operationReference: created.operationReference,
      userId: "user_1",
      sessionId: "session_1",
      requestId: COVERAGE_REQUEST_ID,
      now: COVERAGE_NOW,
      claim: {
        disposition: "acquired",
        operationId: created.command.operationId,
        purpose: "totp_enrolment",
        ceremonyId: created.command.ceremonyId,
        resultingVersion: 1n,
      } as never,
    });
    assert.equal(totpComplete.auditEvent.action, "auth.totp_enrolment.consume");
    assert.equal(totpComplete.auditEvent.securityEventKind, "mfa_enabled");
  });

  test("rejects malformed command bindings before repository access", async () => {
    const factory = createRecoveryRevealCommandFactory({
      uuid: () => "uuid",
    } as never);
    await assert.rejects(() =>
      factory.status({
        operationReference: "short",
        userId: "user_1",
        sessionId: "session_1",
        now: COVERAGE_NOW,
      }),
    );
    await assert.rejects(() =>
      factory.create({
        purpose: "rotation",
        userId: "bad user",
        sessionId: "session_1",
        requestId: COVERAGE_REQUEST_ID,
        now: COVERAGE_NOW,
        expiresAt: new Date(COVERAGE_NOW.getTime() + 60_000),
      }),
    );
    await assert.rejects(() =>
      factory.create({
        purpose: "rotation",
        userId: "user_1",
        sessionId: "bad session",
        requestId: "external-request-id",
        now: COVERAGE_NOW,
        expiresAt: new Date(Number.NaN),
      }),
    );
    await assert.rejects(() =>
      factory.create({
        purpose: "rotation",
        userId: "user_1",
        sessionId: "session_1",
        requestId: "external-request-id",
        now: COVERAGE_NOW,
        expiresAt: new Date(COVERAGE_NOW.getTime() + 60_000),
      }),
    );
    await assert.rejects(() =>
      factory.create({
        purpose: "rotation",
        userId: "user_1",
        sessionId: "session_1",
        requestId: COVERAGE_REQUEST_ID,
        now: new Date(Number.NaN),
        expiresAt: new Date(COVERAGE_NOW.getTime() + 60_000),
      }),
    );
    const invalidReferenceInput = {
      operationReference: "short",
      userId: "user_1",
      sessionId: "session_1",
      requestId: COVERAGE_REQUEST_ID,
      now: COVERAGE_NOW,
      leaseExpiresAt: new Date(COVERAGE_NOW.getTime() + 25_000),
      expectedVersion: 0n,
    };
    await assert.rejects(() => factory.claim(invalidReferenceInput));
    await assert.rejects(() => factory.complete({ ...invalidReferenceInput, claim: {} as never }));
    await assert.rejects(() =>
      factory.failExpired({
        ...invalidReferenceInput,
        failedAt: COVERAGE_NOW,
        claim: {} as never,
      }),
    );
  });

  test("maps create replay conflicts without returning a raw reference", async () => {
    const { coordinator } = createCoordinator();
    const created = await coordinator.create({
      purpose: "rotation",
      userId: "user_1",
      sessionId: "session_1",
      requestId: COVERAGE_REQUEST_ID,
      now: COVERAGE_NOW,
      expiresAt: new Date(COVERAGE_NOW.getTime() + 60_000),
    });
    assert.equal(created.state, "created");

    state.repository.createWithCeremony.mockResolvedValueOnce({
      disposition: "binding_conflict",
    });
    assert.deepEqual(
      await coordinator.create({
        purpose: "rotation",
        userId: "user_1",
        sessionId: "session_1",
        requestId: COVERAGE_REQUEST_ID,
        now: COVERAGE_NOW,
        expiresAt: new Date(COVERAGE_NOW.getTime() + 60_000),
      }),
      { state: "unavailable" },
    );
  });

  test("rejects a purpose mismatch before claim and leaves the operation untouched", async () => {
    const { coordinator } = createCoordinator();
    const result = await attempt(coordinator, "totp_enrolment");

    assert.equal(result.state, "status");
    assert.equal(state.repository.claim.mock.calls.length, 0);
    assert.equal(state.repository.complete.mock.calls.length, 0);
  });

  test("returns existing or raced status without repeating completion", async () => {
    const { coordinator } = createCoordinator();
    state.repository.getStatus.mockResolvedValueOnce({
      status: "pending",
      purpose: "rotation",
      version: 1n,
    });
    assert.equal((await attempt(coordinator)).state, "status");
    assert.equal(state.repository.claim.mock.calls.length, 0);

    state.repository.getStatus
      .mockResolvedValueOnce({
        status: "not_started",
        purpose: "rotation",
        version: 0n,
      })
      .mockResolvedValueOnce({
        status: "completed_secret_lost",
        purpose: "rotation",
        version: 2n,
      });
    state.repository.claim.mockResolvedValueOnce({
      disposition: "version_conflict",
    });
    const raced = await attempt(coordinator);
    assert.equal(raced.state, "status");
    if (raced.state === "status") {
      assert.equal(raced.operation.status, "completed_secret_lost");
    }
    assert.equal(state.repository.complete.mock.calls.length, 0);
  });

  test("preserves the post-claim purpose invariant and a secret-free empty status", async () => {
    const { coordinator } = createCoordinator();
    state.repository.claim.mockResolvedValueOnce({
      disposition: "acquired",
      operationId: "operation_1",
      purpose: "totp_enrolment",
      ceremonyId: "ceremony_1",
      resultingVersion: 1n,
    } as never);
    state.repository.getStatus
      .mockResolvedValueOnce({
        status: "not_started",
        purpose: "rotation",
        version: 0n,
      })
      .mockResolvedValueOnce({
        status: "pending",
        purpose: "rotation",
        version: 1n,
      });
    assert.equal((await attempt(coordinator)).state, "status");
    assert.equal(state.repository.complete.mock.calls.length, 0);

    state.repository.getStatus.mockResolvedValueOnce({ status: "not_found" });
    assert.deepEqual(
      await coordinator.getStatus({
        operationReference: OPERATION_REFERENCE,
        userId: "user_1",
        sessionId: "session_1",
        now: COVERAGE_NOW,
      }),
      { status: "not_found" },
    );
  });

  test("fails an expired lease and returns the durable failed status", async () => {
    const { coordinator } = createCoordinator();
    state.repository.getStatus
      .mockResolvedValueOnce({
        status: "not_started",
        purpose: "rotation",
        version: 0n,
      })
      .mockResolvedValueOnce({
        status: "failed",
        purpose: "rotation",
        version: 2n,
      });
    state.repository.complete.mockResolvedValueOnce({
      disposition: "lease_expired",
    });
    state.repository.failExpiredPending.mockResolvedValueOnce(true);

    const result = await attempt(coordinator);
    assert.equal(result.state, "status");
    if (result.state === "status") assert.equal(result.operation.status, "failed");
    assert.equal(state.repository.failExpiredPending.mock.calls.length, 1);

    state.repository.getStatus
      .mockResolvedValueOnce({
        status: "not_started",
        purpose: "rotation",
        version: 0n,
      })
      .mockResolvedValueOnce({
        status: "pending",
        purpose: "rotation",
        version: 1n,
      });
    state.repository.complete.mockResolvedValueOnce({
      disposition: "state_conflict",
    });
    assert.equal((await attempt(coordinator)).state, "status");
    assert.equal(state.repository.failExpiredPending.mock.calls.length, 1);
  });

  test("never returns a secret when completion did not capture validated codes", async () => {
    const { coordinator } = createCoordinator();
    state.repository.complete.mockResolvedValueOnce({
      disposition: "completed",
      resultingVersion: 2n,
    });
    assert.deepEqual(await attempt(coordinator), { state: "unavailable" });

    state.repository.complete.mockImplementationOnce(
      async (_command, mutations: RecoveryRevealTransactionMutations) => {
        await mutations.rotateRecoveryCodes({} as never, {} as never);
        return { disposition: "completed", resultingVersion: 2n };
      },
    );
    const invalid = createTransactionBoundRecoveryRevealCoordinator({
      database: {} as never,
      commands: commands(),
      mutations: {
        async consumeTotpEnrolment() {
          return ["duplicate", "duplicate"];
        },
        async rotateRecoveryCodes() {
          return ["duplicate", "duplicate"];
        },
      },
    });
    await assert.rejects(() => attempt(invalid));
  });

  test("returns codes only from the mutation running on W05's supplied transaction", async () => {
    const { coordinator, seenTransactions } = createCoordinator();
    const result = await coordinator.claimAndComplete({
      operationReference: OPERATION_REFERENCE,
      purpose: "rotation",
      userId: "user_1",
      sessionId: "session_1",
      requestId: COVERAGE_REQUEST_ID,
      now: COVERAGE_NOW,
    });

    assert.deepEqual(result, {
      state: "revealed",
      recoveryCodes: COVERAGE_CODES,
    });
    assert.deepEqual(seenTransactions, [{ identity: "w05-drizzle-transaction" }]);
    assert.equal(state.repository.claim.mock.calls.length, 1);
    assert.equal(state.repository.complete.mock.calls.length, 1);
  });
});
