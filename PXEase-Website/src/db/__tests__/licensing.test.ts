// @vitest-environment node

import { getTableName, type Table } from "drizzle-orm";
import { describe, expect, it, vi } from "vitest";
import {
  ACTIVATION_CLAIM_CANONICALIZATION,
  type ActivationClaimInput,
  type ActivationClaimPayloadV1,
  type ActivationReplayMachine,
} from "../../contracts/gateways/licensing-repository";
import type { Sha256Digest } from "../../contracts/shared";
import type { Database } from "../client";
import { createActivationStore } from "../licensing";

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
): Readonly<{ database: Database; writes: RecordedWrite[] }> {
  const selections = [...selectResults];
  const writeReturns = [...writeResults];
  const writes: RecordedWrite[] = [];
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
    return builder(writeReturns.shift() ?? [], record);
  };
  const tx = {
    select: () => builder(selections.shift() ?? []),
    insert: (table: Table) => write("insert", table),
    update: (table: Table) => write("update", table),
  };
  const database = {
    ...tx,
    transaction: async <Result>(callback: (value: typeof tx) => Promise<Result>) => callback(tx),
  };
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- deterministic Drizzle test double
  return { database: database as unknown as Database, writes };
}

function statefulActivationRetryDatabase(): Readonly<{
  database: Database;
  receipt: () => Readonly<Record<string, unknown>> | undefined;
}> {
  let receipt: Record<string, unknown> | undefined;
  type Operation = "insert" | "select" | "update";
  const builder = (operation: Operation) => {
    let values: Record<string, unknown> = {};
    const execute = (): readonly unknown[] => {
      if (operation === "select") return receipt ? [{ ...receipt }] : [];
      if (operation === "insert") {
        if (receipt) return [];
        receipt = { id: "operation-stateful", availableAt: NOW, ...values };
      } else {
        if (!receipt) return [];
        receipt = { ...receipt, ...values };
      }
      return [{ id: receipt.id }];
    };
    const chain = new Proxy(
      {},
      {
        get(_target, property) {
          if (property === "then") {
            return (resolve: (value: readonly unknown[]) => unknown) => resolve(execute());
          }
          return (value: unknown) => {
            if (property === "values" || property === "set") {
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
    insert: () => builder("insert"),
    select: () => builder("select"),
    update: () => builder("update"),
  };
  const database = {
    ...transaction,
    transaction: async <Result>(callback: (value: typeof transaction) => Promise<Result>) =>
      callback(transaction),
  };
  return {
    // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- stateful Drizzle test double
    database: database as unknown as Database,
    receipt: () => receipt,
  };
}

const NOW = new Date("2026-08-29T12:00:00.000Z");
const PSEUDONYM = "A".repeat(43);
const payload = fixture<ActivationClaimPayloadV1>({
  schemaVersion: 1,
  canonicalization: ACTIVATION_CLAIM_CANONICALIZATION,
  actor: {
    kind: "user",
    userId: "user-1",
    sessionId: "session-1",
    activeOrganizationId: "organisation-1",
  },
  action: "activate_device",
  resource: {
    localLicenceId: "licence-local-1",
    externalLicenceId: "licence-keygen-1",
  },
  environment: "sandbox",
  device: {
    deviceBindingPseudonym: PSEUDONYM,
    label: "Test Mac",
    platform: "macos",
    architecture: "arm64",
  },
});
const claimInput: ActivationClaimInput = {
  requestKey: "activation-request-key-0001",
  payload,
};
const machine: ActivationReplayMachine = {
  externalMachineId: "machine-keygen-1",
  externalLicenceId: "licence-keygen-1",
  label: "Test Mac",
  platform: "macos",
  architecture: "arm64",
  activatedAt: "2026-08-29T11:59:00.000Z",
  lastSeenAt: null,
  updatedAt: "2026-08-29T12:00:00.000Z",
};
const DIGEST = fixture<Sha256Digest>("a".repeat(64));

describe("durable activation claims", () => {
  it("atomically binds a request key to a secret-free canonical payload", async () => {
    const scripted = scriptedDatabase([], [[{ id: "operation-1" }]]);
    const result = await createActivationStore(scripted.database, () => NOW).claim(claimInput);

    expect(result).toMatchObject({
      status: "acquired",
      operationId: "operation-1",
    });
    expect(scripted.writes[0]?.values).toMatchObject({
      kind: "activate_device",
      licenseId: "licence-local-1",
      status: "processing",
      requestPayload: payload,
      leaseExpiresAt: new Date("2026-08-29T12:02:00.000Z"),
    });
    expect(scripted.writes[0]?.values).not.toHaveProperty("fingerprint");
  });

  it.each([
    [
      "payload mismatch",
      {
        id: "operation-1",
        status: "processing",
        outcome: null,
        requestPayloadDigest: DIGEST,
        providerProjection: null,
        leaseExpiresAt: new Date("2026-08-29T12:01:00.000Z"),
      },
      "payload_mismatch",
    ],
    [
      "successful terminal replay",
      {
        id: "operation-1",
        status: "succeeded",
        outcome: "activated",
        requestPayloadDigest: "computed",
        providerProjection: machine,
        leaseExpiresAt: null,
      },
      "duplicate",
    ],
    [
      "limit terminal replay",
      {
        id: "operation-1",
        status: "denied",
        outcome: "limit_reached",
        requestPayloadDigest: "computed",
        providerProjection: null,
        leaseExpiresAt: null,
      },
      "duplicate",
    ],
    [
      "fingerprint terminal replay",
      {
        id: "operation-1",
        status: "denied",
        outcome: "fingerprint_conflict",
        requestPayloadDigest: "computed",
        providerProjection: null,
        leaseExpiresAt: null,
      },
      "duplicate",
    ],
    [
      "queued recovery",
      {
        id: "operation-1",
        status: "queued",
        outcome: "vendor_unavailable",
        requestPayloadDigest: "computed",
        providerProjection: null,
        leaseExpiresAt: null,
      },
      "acquired",
    ],
    [
      "expired lease recovery",
      {
        id: "operation-1",
        status: "processing",
        outcome: null,
        requestPayloadDigest: "computed",
        providerProjection: null,
        leaseExpiresAt: new Date("2026-08-29T11:59:00.000Z"),
      },
      "acquired",
    ],
    [
      "live lease",
      {
        id: "operation-1",
        status: "processing",
        outcome: null,
        requestPayloadDigest: "computed",
        providerProjection: null,
        leaseExpiresAt: new Date("2026-08-29T12:01:00.000Z"),
      },
      "busy",
    ],
  ] as const)("handles %s deterministically", async (_label, existing, expected) => {
    const first = scriptedDatabase([], [[{ id: "operation-probe" }]]);
    const computed = await createActivationStore(first.database, () => NOW).claim(claimInput);
    expect(computed.status).toBe("acquired");
    const payloadDigest = fixture<{ payloadDigest: string }>(computed).payloadDigest;
    const scripted = scriptedDatabase(
      [
        [
          {
            availableAt: NOW,
            ...existing,
            requestPayloadDigest:
              existing.requestPayloadDigest === "computed"
                ? payloadDigest
                : existing.requestPayloadDigest,
          },
        ],
      ],
      [[], []],
    );

    const result = await createActivationStore(scripted.database, () => NOW).claim(claimInput);
    expect(result.status).toBe(expected);
    // oxlint-disable-next-line vitest/no-conditional-expect -- outcome assertion follows table-driven expected state
    if (expected === "duplicate") expect(result).toHaveProperty("outcome");
    if (expected === "acquired") {
      // oxlint-disable-next-line vitest/no-conditional-expect -- write assertion follows table-driven expected state
      expect(scripted.writes.map((write) => write.operation)).toEqual(["insert", "update"]);
    }
  });

  it("fails if a conflicting receipt disappears while locked", async () => {
    const scripted = scriptedDatabase([[]], [[]]);
    await expect(
      createActivationStore(scripted.database, () => NOW).claim(claimInput),
    ).rejects.toThrow("receipt disappeared");
  });

  it.each([
    ["short request key", { ...claimInput, requestKey: "short" }, "request key"],
    ["bad schema", { ...claimInput, payload: { ...payload, schemaVersion: 2 } }, "contract"],
    ["bad action", { ...claimInput, payload: { ...payload, action: "reveal_key" } }, "contract"],
    ["bad actor", { ...claimInput, payload: { ...payload, actor: { kind: "provider" } } }, "actor"],
    [
      "bad pseudonym",
      {
        ...claimInput,
        payload: {
          ...payload,
          device: { ...payload.device, deviceBindingPseudonym: "raw" },
        },
      },
      "HMAC",
    ],
    [
      "bad platform",
      {
        ...claimInput,
        payload: {
          ...payload,
          device: { ...payload.device, platform: "windows" },
        },
      },
      "platform",
    ],
    [
      "bad environment",
      { ...claimInput, payload: { ...payload, environment: "live" } },
      "environment",
    ],
    [
      "bad label",
      {
        ...claimInput,
        payload: {
          ...payload,
          device: { ...payload.device, label: "bad\nlabel" },
        },
      },
      "label",
    ],
  ])("rejects %s before persistence", async (_label, input, message) => {
    const database = scriptedDatabase().database;
    await expect(
      createActivationStore(database, () => NOW).claim(fixture<ActivationClaimInput>(input)),
    ).rejects.toThrow(message);
  });

  it("rejects an invalid claim clock", async () => {
    await expect(
      createActivationStore(scriptedDatabase().database, () => new Date("invalid")).claim(
        claimInput,
      ),
    ).rejects.toThrow("clock");
  });
});

describe("durable activation replay and completion", () => {
  it.each(["processing", "queued", "succeeded", "denied", "manual_review"] as const)(
    "reconstructs a validated %s claim",
    async (state) => {
      const scripted = scriptedDatabase([
        [{ id: "operation-1", state, payloadDigest: DIGEST, payload, availableAt: NOW }],
      ]);
      await expect(
        createActivationStore(scripted.database).getDurableClaim("operation-1"),
      ).resolves.toEqual({
        operationId: "operation-1",
        state,
        payloadDigest: DIGEST,
        payload,
        availableAt: "2026-08-29T12:00:00.000Z",
      });
    },
  );

  it("distinguishes missing and corrupt durable claims", async () => {
    await expect(
      createActivationStore(scriptedDatabase([[]]).database).getDurableClaim("missing"),
    ).resolves.toBeUndefined();
    await expect(
      createActivationStore(
        scriptedDatabase([
          [
            {
              id: "operation-1",
              state: "expired",
              payloadDigest: DIGEST,
              payload,
              availableAt: NOW,
            },
          ],
        ]).database,
      ).getDurableClaim("operation-1"),
    ).rejects.toThrow("state is invalid");
    await expect(
      createActivationStore(
        scriptedDatabase([
          [
            {
              id: "operation-1",
              state: "queued",
              payloadDigest: "raw",
              payload,
              availableAt: NOW,
            },
          ],
        ]).database,
      ).getDurableClaim("operation-1"),
    ).rejects.toThrow("digest is invalid");
    await expect(
      createActivationStore(
        scriptedDatabase([
          [
            {
              id: "operation-1",
              state: "queued",
              payloadDigest: DIGEST,
              payload: null,
              availableAt: NOW,
            },
          ],
        ]).database,
      ).getDurableClaim("operation-1"),
    ).rejects.toThrow("payload is unavailable");
  });

  it("commits projection, label, count, and receipt in one transaction", async () => {
    const scripted = scriptedDatabase(
      [[{ payload }], [{ id: "licence-local-1", environment: "sandbox" }]],
      [
        [{ id: "activation-local-1", licenseId: "licence-local-1" }],
        [],
        [],
        [{ id: "operation-1" }],
      ],
    );
    await expect(
      createActivationStore(scripted.database, () => NOW).complete({
        operationId: "operation-1",
        machine,
      }),
    ).resolves.toBeUndefined();
    expect(scripted.writes.map((write) => `${write.operation}:${write.table}`)).toEqual([
      "insert:license_activations",
      "insert:device_labels",
      "update:licenses",
      "update:licensing_operation_receipts",
    ]);
    expect(scripted.writes[0]?.values).toMatchObject({
      licenseId: "licence-local-1",
      keygenMachineId: machine.externalMachineId,
      status: "active",
      architecture: "arm64",
      lastSeenAt: null,
    });
    expect(scripted.writes.at(-1)?.values).toMatchObject({
      status: "succeeded",
      outcome: "activated",
      providerProjection: machine,
    });
  });

  it.each([
    ["missing receipt", [], [], "claim is no longer active"],
    ["provider mismatch", [{ payload }], [], "provider licence does not match"],
    ["missing licence", [{ payload }], [], "mapping is unavailable"],
  ] as const)("rejects %s", async (_label, receiptRows, licenceRows, message) => {
    const mismatched = message.includes("provider")
      ? { ...machine, externalLicenceId: "different" }
      : machine;
    await expect(
      createActivationStore(
        scriptedDatabase([receiptRows, licenceRows]).database,
        () => NOW,
      ).complete({
        operationId: "operation-1",
        machine: mismatched,
      }),
    ).rejects.toThrow(message);
  });

  it("rejects malformed provider times before opening a transaction", async () => {
    await expect(
      createActivationStore(scriptedDatabase().database).complete({
        operationId: "operation-1",
        machine: { ...machine, activatedAt: "not-a-date" },
      }),
    ).rejects.toThrow("activatedAt");
    await expect(
      createActivationStore(scriptedDatabase().database).complete({
        operationId: "operation-1",
        machine: { ...machine, updatedAt: "not-a-date" },
      }),
    ).rejects.toThrow("updatedAt");
    await expect(
      createActivationStore(scriptedDatabase().database).complete({
        operationId: "operation-1",
        machine: { ...machine, lastSeenAt: "not-a-date" },
      }),
    ).rejects.toThrow("lastSeenAt");
  });

  it.each([
    ["completeDenied", [{ id: "operation-1" }]],
    ["queue", [{ id: "operation-1" }]],
    ["markManualReview", [{ id: "operation-1" }]],
  ] as const)("persists %s terminal/retry state", async (method, rows) => {
    const scripted = scriptedDatabase([], [rows]);
    const store = createActivationStore(scripted.database, () => NOW);
    if (method === "completeDenied") {
      await store.completeDenied({
        operationId: "operation-1",
        outcome: "limit_reached",
      });
      // oxlint-disable-next-line vitest/no-conditional-expect -- method-specific persisted state
      expect(scripted.writes[0]?.values).toMatchObject({
        status: "denied",
        outcome: "limit_reached",
      });
    } else if (method === "queue") {
      await store.queue({
        operationId: "operation-1",
        reason: "vendor_unavailable",
        retryAt: fixture("2026-08-29T12:00:30.000Z"),
      });
      // oxlint-disable-next-line vitest/no-conditional-expect -- method-specific persisted state
      expect(scripted.writes[0]?.values).toMatchObject({
        status: "queued",
        outcome: "vendor_unavailable",
        availableAt: new Date("2026-08-29T12:00:30.000Z"),
      });
    } else {
      await store.markManualReview({
        operationId: "operation-1",
        externalMachineIds: ["m1", "m2"],
      });
      // oxlint-disable-next-line vitest/no-conditional-expect -- method-specific persisted state
      expect(scripted.writes[0]?.values).toMatchObject({
        status: "manual_review",
        providerProjection: { externalMachineIds: ["m1", "m2"] },
      });
    }
  });

  it.each(["completeDenied", "queue", "markManualReview"] as const)(
    "rejects lost %s claims",
    async (method) => {
      const store = createActivationStore(scriptedDatabase([], [[]]).database, () => NOW);
      const promise =
        method === "completeDenied"
          ? store.completeDenied({
              operationId: "operation-1",
              outcome: "fingerprint_conflict",
            })
          : method === "queue"
            ? store.queue({
                operationId: "operation-1",
                reason: "ambiguous_activation",
                retryAt: fixture("2026-08-29T12:00:30.000Z"),
              })
            : store.markManualReview({
                operationId: "operation-1",
                externalMachineIds: [],
              });
      await expect(promise).rejects.toThrow("no longer active");
    },
  );

  it("uses the queued durable retry time to control later claim eligibility", async () => {
    const stateful = statefulActivationRetryDatabase();
    let now = NOW;
    const store = createActivationStore(stateful.database, () => now);
    await expect(store.claim(claimInput)).resolves.toMatchObject({
      status: "acquired",
      operationId: "operation-stateful",
    });
    await store.queue({
      operationId: "operation-stateful",
      reason: "vendor_unavailable",
      retryAt: fixture("2026-08-29T12:00:30.000Z"),
    });
    expect(stateful.receipt()).toMatchObject({
      status: "queued",
      availableAt: new Date("2026-08-29T12:00:30.000Z"),
    });

    now = new Date("2026-08-29T12:00:29.999Z");
    await expect(store.claim(claimInput)).resolves.toEqual({ status: "busy" });
    expect(stateful.receipt()).toMatchObject({ status: "queued" });

    now = new Date("2026-08-29T12:00:30.000Z");
    await expect(store.claim(claimInput)).resolves.toMatchObject({
      status: "acquired",
      operationId: "operation-stateful",
    });
    expect(stateful.receipt()).toMatchObject({
      status: "processing",
      availableAt: now,
    });
  });

  it.each([
    ["malformed", "not-a-date", "valid date-time"],
    ["past", "2026-08-29T11:59:59.000Z", "after now"],
    ["too distant", "2026-08-29T13:00:01.000Z", "no more than 3600 seconds"],
  ] as const)("rejects a %s activation retry time", async (_label, retryAt, message) => {
    await expect(
      createActivationStore(scriptedDatabase().database, () => NOW).queue({
        operationId: "operation-1",
        reason: "vendor_unavailable",
        retryAt: fixture(retryAt),
      }),
    ).rejects.toThrow(message);
  });

  it("rejects an invalid retry scheduling clock", async () => {
    await expect(
      createActivationStore(scriptedDatabase().database, () => new Date("invalid")).queue({
        operationId: "operation-1",
        reason: "vendor_unavailable",
        retryAt: fixture("2026-08-29T12:00:30.000Z"),
      }),
    ).rejects.toThrow("clock");
  });
});
