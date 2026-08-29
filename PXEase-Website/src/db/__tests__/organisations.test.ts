// @vitest-environment node

import { getTableName, type Table } from "drizzle-orm";
import { describe, expect, it, vi } from "vitest";
import type { AuditEvent } from "../../contracts/audit";
import type { AuthenticatedPrincipal } from "../../contracts/auth";
import type {
  AcceptOrganisationInvitationTransaction,
  ChangeOrganisationRoleTransaction,
  RemoveOrganisationMemberTransaction,
  RequestOrganisationDeletionTransaction,
  TransferOrganisationOwnershipTransaction,
} from "../../contracts/gateways/organisation-transaction";
import type {
  OrganisationAggregateVersion,
  OrganisationConsequenceRevision,
} from "../../contracts/organisations";
import type { RequestId } from "../../contracts/shared";
import type { Database } from "../client";
import {
  encodeOrganisationAggregateVersion,
  encodeOrganisationConsequenceRevision,
  organisationTransactionGateway,
} from "../organisations";

vi.mock("server-only", () => ({}));
vi.mock("@/lib/security/rate-limit", () => import("../../lib/security/rate-limit"));

interface RecordedWrite {
  readonly operation: "insert" | "update" | "delete";
  readonly table: string;
  values?: unknown;
}

// oxlint-disable-next-line typescript/no-unnecessary-type-parameters -- reusable branded fixture boundary
function fixture<T>(value: unknown): T {
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- checked test fixture boundary
  return value as T;
}

function scriptedDatabase(selectResults: readonly (readonly unknown[])[]): Readonly<{
  database: Database;
  writes: RecordedWrite[];
}> {
  const selections = [...selectResults];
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
    return builder([], record);
  };
  const tx = {
    select: () => builder(selections.shift() ?? []),
    insert: (table: Table) => write("insert", table),
    update: (table: Table) => write("update", table),
    delete: (table: Table) => write("delete", table),
  };
  const database = {
    transaction: async <Result>(callback: (value: typeof tx) => Promise<Result>) => callback(tx),
  };
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- deterministic Drizzle test double
  return { database: database as unknown as Database, writes };
}

const REQUEST_ID = fixture<RequestId>("018f0000-0000-7000-8000-000000000001");
const AGGREGATE = fixture<OrganisationAggregateVersion>("3");
const CONSEQUENCE = fixture<OrganisationConsequenceRevision>("7");
const OCCURRED_AT = "2026-08-29T11:00:00.000Z";
const principal = fixture<AuthenticatedPrincipal>({
  kind: "authenticated",
  requestId: REQUEST_ID,
  userId: "actor-user",
  sessionId: "actor-session",
  emailVerified: true,
  activeOrganisation: { id: "organisation-1", role: "owner" },
  assurance: {
    level: "aal2",
    methods: ["passkey"],
    authenticatedAt: OCCURRED_AT,
    freshUntil: "2026-08-29T11:05:00.000Z",
  },
});
const audit = fixture<AuditEvent>({
  id: "018f0000-0000-7000-8000-000000000002",
  occurredAt: OCCURRED_AT,
  requestId: REQUEST_ID,
  actor: {
    kind: "user",
    userId: principal.userId,
    sessionId: principal.sessionId,
    activeOrganizationId: principal.activeOrganisation?.id,
  },
  action: "organisation.fixture",
  target: { type: "organisation", opaqueId: "organisation-1" },
  outcome: "succeeded",
  context: { source: "transaction-test" },
});
const org = {
  id: "organisation-1",
  name: "IPXEase Test Organisation",
  aggregateVersion: 3n,
  consequenceRevision: 7n,
  deletionState: "active",
};
const actor = { id: "membership-owner", role: "owner" };
const target = {
  id: "membership-target",
  organizationId: org.id,
  userId: "target-user",
  role: "member",
  createdAt: new Date("2026-08-01T09:00:00.000Z"),
  name: "Taylor Member",
  email: "taylor@example.test",
};
const recipient = {
  userId: target.userId,
  name: target.name,
  email: target.email,
  locale: "en-GB",
};

function failedCode(result: unknown): string | undefined {
  return fixture<{ problem?: { code?: string } }>(result).problem?.code;
}

describe("organisation version encoding", () => {
  it("encodes non-negative opaque revisions and rejects impossible values", () => {
    expect(encodeOrganisationAggregateVersion(0n)).toBe("0");
    expect(encodeOrganisationConsequenceRevision(42n)).toBe("42");
    expect(() => encodeOrganisationAggregateVersion(-1n)).toThrow("cannot be negative");
    expect(() => encodeOrganisationConsequenceRevision(-1n)).toThrow("cannot be negative");
  });
});

describe("organisation locked transaction gateway", () => {
  it("changes a non-owner role with audit and one canonical notification", async () => {
    const scripted = scriptedDatabase([[org], [actor], [target], [recipient]]);
    const transaction = fixture<ChangeOrganisationRoleTransaction>({
      command: {
        principal,
        memberId: target.id,
        role: "billing",
        expectedAggregateVersion: AGGREGATE,
        expectedConsequenceRevision: CONSEQUENCE,
        requestId: REQUEST_ID,
      },
      auditEvent: audit,
    });

    await expect(
      organisationTransactionGateway(scripted.database).changeMemberRole(transaction),
    ).resolves.toMatchObject({
      status: "succeeded",
      data: {
        member: {
          memberId: target.id,
          role: "billing",
          maskedEmail: "t***@example.test",
          isCurrentPrincipal: false,
        },
        aggregateVersion: "4",
        consequenceRevision: "8",
      },
    });
    expect(scripted.writes.map((write) => `${write.operation}:${write.table}`)).toEqual([
      "update:member",
      "update:organization",
      "insert:audit_events",
      "insert:email_intents",
    ]);
    expect(scripted.writes.at(-1)?.values).toMatchObject({
      kind: "organisation_member_role_changed",
      presentation: { roleLabel: "billing" },
    });
  });

  it("removes assignments and queues one secret-free device job per activation", async () => {
    const assignments = [{ id: "assignment-1", licenseId: "licence-1" }];
    const activations = [{ id: "activation-1", licenseId: "licence-1" }];
    const scripted = scriptedDatabase([
      [org],
      [actor],
      [target],
      assignments,
      activations,
      [recipient],
    ]);
    const transaction = fixture<RemoveOrganisationMemberTransaction>({
      command: {
        principal,
        memberId: target.id,
        expectedAggregateVersion: AGGREGATE,
        expectedConsequenceRevision: CONSEQUENCE,
        requestId: REQUEST_ID,
      },
      auditEvent: {
        ...audit,
        actor: { kind: "system", component: "membership-worker" },
      },
      licensingImpact: {
        contract: "ipxease.organisation-member-licensing-impact.v1",
        membershipId: target.id,
        revision: CONSEQUENCE,
        assignedLicences: 1,
        assignedDevices: 1,
      },
    });

    await expect(
      organisationTransactionGateway(scripted.database).removeMember(transaction),
    ).resolves.toMatchObject({
      status: "succeeded",
      data: {
        removedMemberId: target.id,
        aggregateVersion: "4",
        consequenceRevision: "8",
        licensing: {
          previousRevision: "7",
          resultingRevision: "8",
          releasedAssignmentCount: 1,
          queuedDeviceDeactivationCount: 1,
        },
      },
    });
    expect(scripted.writes.find((write) => write.table === "outbox_jobs")?.values).toEqual([
      expect.objectContaining({
        kind: "deactivate_device",
        payload: expect.objectContaining({
          licenceId: "licence-1",
          activationId: "activation-1",
          membershipId: target.id,
          consequenceRevision: "8",
        }),
      }),
    ]);
    expect(scripted.writes.map((write) => `${write.operation}:${write.table}`)).toContain(
      "delete:member",
    );
  });

  it("removes a member with no assigned licences without fabricating jobs", async () => {
    const scripted = scriptedDatabase([[org], [actor], [target], [], [recipient]]);
    const transaction = fixture<RemoveOrganisationMemberTransaction>({
      command: {
        principal,
        memberId: target.id,
        expectedAggregateVersion: AGGREGATE,
        expectedConsequenceRevision: CONSEQUENCE,
        requestId: REQUEST_ID,
      },
      auditEvent: audit,
      licensingImpact: {
        revision: CONSEQUENCE,
        assignedLicences: 0,
        assignedDevices: 0,
      },
    });

    await expect(
      organisationTransactionGateway(scripted.database).removeMember(transaction),
    ).resolves.toMatchObject({
      status: "succeeded",
      data: {
        licensing: {
          releasedAssignmentCount: 0,
          queuedDeviceDeactivationCount: 0,
        },
      },
    });
    expect(scripted.writes.map((write) => write.table)).not.toContain("outbox_jobs");
  });

  it("transfers ownership and derives both recipient-specific notifications", async () => {
    const previousOwner = {
      ...target,
      id: actor.id,
      userId: "actor-user",
      role: "owner",
    };
    const successor = {
      ...target,
      id: "membership-successor",
      userId: "successor-user",
    };
    const previousRecipient = {
      userId: previousOwner.userId,
      name: "Previous Owner",
      email: "previous@example.test",
      locale: null,
    };
    const successorRecipient = {
      userId: successor.userId,
      name: "New Owner",
      email: "new@example.test",
      locale: "cy-GB",
    };
    const scripted = scriptedDatabase([
      [org],
      [actor],
      [successor],
      [previousOwner],
      [previousRecipient],
      [successorRecipient],
    ]);
    const transaction = fixture<TransferOrganisationOwnershipTransaction>({
      command: {
        principal,
        successorMemberId: successor.id,
        expectedAggregateVersion: AGGREGATE,
        expectedConsequenceRevision: CONSEQUENCE,
        requestId: REQUEST_ID,
      },
      auditEvent: {
        ...audit,
        actor: { kind: "provider", provider: "better_auth" },
      },
    });

    await expect(
      organisationTransactionGateway(scripted.database).transferOwnership(transaction),
    ).resolves.toMatchObject({
      status: "succeeded",
      data: { aggregateVersion: "4", consequenceRevision: "8" },
    });
    const emails = scripted.writes.filter((write) => write.table === "email_intents");
    expect(emails).toHaveLength(2);
    expect(emails.map((email) => email.values)).toEqual([
      expect.objectContaining({
        locale: "en-GB",
        presentation: expect.objectContaining({
          recipientRole: "previous_owner",
        }),
      }),
      expect.objectContaining({
        locale: "cy-GB",
        presentation: expect.objectContaining({ recipientRole: "new_owner" }),
      }),
    ]);
  });

  it.each([
    [0, 0, "scheduled", "deletion_pending", 1],
    [1, 0, "blocked", "deletion_blocked", 0],
    [0, 1, "blocked", "deletion_blocked", 0],
  ] as const)(
    "records deletion decision for entitlement=%i licence=%i",
    async (entitlementCount, licenceCount, disposition, deletionState, outboxCount) => {
      const scripted = scriptedDatabase([
        [org],
        [actor],
        [{ value: entitlementCount }],
        [{ value: licenceCount }],
      ]);
      const transaction = fixture<RequestOrganisationDeletionTransaction>({
        command: {
          principal,
          expectedAggregateVersion: AGGREGATE,
          expectedConsequenceRevision: CONSEQUENCE,
          requestId: REQUEST_ID,
        },
        auditEvent: audit,
        consequences: [
          {
            kind: "delete_organisation",
            dedupeKeyDigest: "a".repeat(64),
            aggregateType: "organisation",
            aggregateId: org.id,
            payload: { schemaVersion: 1, data: { organisationId: org.id } },
            availableAt: OCCURRED_AT,
            maxAttempts: 4,
          },
        ],
      });

      await expect(
        organisationTransactionGateway(scripted.database).requestDeletion(transaction),
      ).resolves.toMatchObject({ status: "succeeded", data: { disposition } });
      expect(scripted.writes.find((write) => write.table === "organization")?.values).toMatchObject(
        {
          deletionState,
        },
      );
      expect(scripted.writes.filter((write) => write.table === "outbox_jobs")).toHaveLength(
        outboxCount,
      );
    },
  );

  it("accepts an invitation under the locked entitlement member limit", async () => {
    const invitationRow = {
      id: "invitation-1",
      organizationId: org.id,
      email: "new@example.test",
      status: "pending",
      role: "admin",
      expiresAt: new Date("2026-08-30T11:00:00.000Z"),
    };
    const scripted = scriptedDatabase([
      [invitationRow],
      [org],
      [{ name: "New Member", email: "NEW@example.test" }],
      [],
      [{ memberLimit: 5 }],
      [{ value: 2 }],
      [
        {
          userId: "new-user",
          name: "New Member",
          email: "new@example.test",
          locale: null,
        },
      ],
    ]);
    const transaction = fixture<AcceptOrganisationInvitationTransaction>({
      command: {
        principal: {
          ...principal,
          userId: "new-user",
          activeOrganisation: undefined,
        },
        invitationId: invitationRow.id,
        memberId: "membership-new",
        requestId: REQUEST_ID,
      },
      auditEvent: audit,
    });

    await expect(
      organisationTransactionGateway(scripted.database).acceptInvitationWithMemberLimit(
        transaction,
      ),
    ).resolves.toMatchObject({
      status: "succeeded",
      data: {
        disposition: "accepted",
        member: {
          memberId: "membership-new",
          role: "admin",
          maskedEmail: "N***@example.test",
          isCurrentPrincipal: true,
        },
        aggregateVersion: "4",
        consequenceRevision: "8",
      },
    });
    expect(scripted.writes.map((write) => write.table)).toEqual([
      "member",
      "invitation",
      "organization",
      "audit_events",
      "email_intents",
    ]);
  });

  it("replays an already accepted invitation without duplicate writes", async () => {
    const invitationRow = {
      id: "invitation-1",
      organizationId: org.id,
      email: target.email,
      status: "accepted",
      role: "member",
      expiresAt: new Date("2026-08-30T11:00:00.000Z"),
    };
    const scripted = scriptedDatabase([
      [invitationRow],
      [org],
      [{ name: target.name, email: target.email }],
      [target],
    ]);
    const transaction = fixture<AcceptOrganisationInvitationTransaction>({
      command: {
        principal: { ...principal, userId: target.userId },
        invitationId: invitationRow.id,
        memberId: target.id,
        requestId: REQUEST_ID,
      },
      auditEvent: audit,
    });

    await expect(
      organisationTransactionGateway(scripted.database).acceptInvitationWithMemberLimit(
        transaction,
      ),
    ).resolves.toMatchObject({
      status: "succeeded",
      data: { disposition: "already_accepted" },
    });
    expect(scripted.writes).toEqual([]);
  });

  it("fails before opening a transaction when no active organisation is selected", async () => {
    const database = fixture<Database>({
      transaction: () => {
        throw new Error("transaction must not start");
      },
    });
    const gateway = organisationTransactionGateway(database);
    const noOrganisation = { ...principal, activeOrganisation: undefined };
    const common = {
      principal: noOrganisation,
      expectedAggregateVersion: AGGREGATE,
      expectedConsequenceRevision: CONSEQUENCE,
      requestId: REQUEST_ID,
    };

    expect(
      failedCode(
        await gateway.changeMemberRole(
          fixture({
            command: { ...common, memberId: target.id, role: "admin" },
            auditEvent: audit,
          }),
        ),
      ),
    ).toBe("forbidden");
    expect(
      failedCode(
        await gateway.removeMember(
          fixture({
            command: { ...common, memberId: target.id },
            auditEvent: audit,
            licensingImpact: {
              revision: CONSEQUENCE,
              assignedLicences: 0,
              assignedDevices: 0,
            },
          }),
        ),
      ),
    ).toBe("forbidden");
    expect(
      failedCode(
        await gateway.transferOwnership(
          fixture({
            command: { ...common, successorMemberId: target.id },
            auditEvent: audit,
          }),
        ),
      ),
    ).toBe("forbidden");
    expect(
      failedCode(
        await gateway.requestDeletion(
          fixture({ command: common, auditEvent: audit, consequences: [] }),
        ),
      ),
    ).toBe("forbidden");
  });

  it.each([
    [[], "conflict"],
    [[{ ...org, deletionState: "deletion_pending" }], "conflict"],
    [[org], "forbidden"],
    [[org], "forbidden"],
    [[org], "conflict"],
  ] as const)("fails closed for invalid change-role lock state %#", async (orgRows, code) => {
    const extra =
      orgRows.length === 0 || orgRows[0]?.deletionState !== "active"
        ? []
        : code === "forbidden"
          ? [[code === "forbidden" ? { id: "member", role: "member" } : actor]]
          : [[actor]];
    const scripted = scriptedDatabase([orgRows, ...extra]);
    const transaction = fixture<ChangeOrganisationRoleTransaction>({
      command: {
        principal,
        memberId: target.id,
        role: "admin",
        expectedAggregateVersion:
          code === "conflict" && orgRows[0] === org ? fixture("99") : AGGREGATE,
        expectedConsequenceRevision: CONSEQUENCE,
        requestId: REQUEST_ID,
      },
      auditEvent: audit,
    });
    const result = await organisationTransactionGateway(scripted.database).changeMemberRole(
      transaction,
    );
    expect(failedCode(result)).toBe(code);
  });

  it.each([
    ["missing target", [[org], [actor], []], AGGREGATE, "not_found"],
    [
      "owner target",
      [[org], [actor], [{ ...target, role: "owner" }]],
      AGGREGATE,
      "state_transition_rejected",
    ],
    ["missing recipient", [[org], [actor], [target], []], AGGREGATE, "conflict"],
    ["malformed revision", [[org], [actor]], fixture("not-a-revision"), "conflict"],
  ] as const)("rejects change-role %s", async (_label, selections, aggregate, code) => {
    const transaction = fixture<ChangeOrganisationRoleTransaction>({
      command: {
        principal,
        memberId: target.id,
        role: "admin",
        expectedAggregateVersion: aggregate,
        expectedConsequenceRevision: CONSEQUENCE,
        requestId: REQUEST_ID,
      },
      auditEvent: audit,
    });
    const result = await organisationTransactionGateway(
      scriptedDatabase(selections).database,
    ).changeMemberRole(transaction);
    expect(failedCode(result)).toBe(code);
  });

  it.each([
    [
      "stale licensing revision",
      [[org], [actor]],
      { revision: fixture("6"), assignedLicences: 0, assignedDevices: 0 },
    ],
    [
      "assignment count drift",
      [[org], [actor], [target], []],
      { revision: CONSEQUENCE, assignedLicences: 1, assignedDevices: 0 },
    ],
    [
      "missing recipient",
      [[org], [actor], [target], [], []],
      { revision: CONSEQUENCE, assignedLicences: 0, assignedDevices: 0 },
    ],
  ] as const)("rejects member removal on %s", async (_label, selections, impact) => {
    const result = await organisationTransactionGateway(
      scriptedDatabase(selections).database,
    ).removeMember(
      fixture<RemoveOrganisationMemberTransaction>({
        command: {
          principal,
          memberId: target.id,
          expectedAggregateVersion: AGGREGATE,
          expectedConsequenceRevision: CONSEQUENCE,
          requestId: REQUEST_ID,
        },
        auditEvent: audit,
        licensingImpact: impact,
      }),
    );
    expect(failedCode(result)).toBe("conflict");
  });

  it.each([
    ["missing successor", [[org], [actor], []], "not_found"],
    ["owner successor", [[org], [actor], [{ ...target, role: "owner" }]], "not_found"],
    ["missing current owner", [[org], [actor], [target], []], "conflict"],
    [
      "missing recipient",
      [[org], [actor], [target], [{ ...target, id: actor.id, userId: principal.userId }], [], []],
      "conflict",
    ],
  ] as const)("rejects ownership transfer for %s", async (_label, selections, code) => {
    const result = await organisationTransactionGateway(
      scriptedDatabase(selections).database,
    ).transferOwnership(
      fixture<TransferOrganisationOwnershipTransaction>({
        command: {
          principal,
          successorMemberId: target.id,
          expectedAggregateVersion: AGGREGATE,
          expectedConsequenceRevision: CONSEQUENCE,
          requestId: REQUEST_ID,
        },
        auditEvent: audit,
      }),
    );
    expect(failedCode(result)).toBe(code);
  });

  it.each([
    ["missing invitation", [[]], "not_found"],
    [
      "inactive organisation",
      [
        [{ id: "invitation-1", organizationId: org.id }],
        [{ ...org, deletionState: "deletion_pending" }],
      ],
      "conflict",
    ],
    [
      "mismatched account",
      [
        [
          {
            id: "invitation-1",
            organizationId: org.id,
            email: "other@example.test",
          },
        ],
        [org],
        [{ name: "Person", email: "person@example.test" }],
      ],
      "forbidden",
    ],
  ] as const)("rejects invitation acceptance for %s", async (_label, selections, code) => {
    const result = await organisationTransactionGateway(
      scriptedDatabase(selections).database,
    ).acceptInvitationWithMemberLimit(
      fixture<AcceptOrganisationInvitationTransaction>({
        command: {
          principal,
          invitationId: "invitation-1",
          memberId: "member-new",
          requestId: REQUEST_ID,
        },
        auditEvent: audit,
      }),
    );
    expect(failedCode(result)).toBe(code);
  });
});
