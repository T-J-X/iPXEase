/* oxlint-disable typescript/no-unsafe-type-assertion -- deliberate W05 branded transaction fixtures */
import assert from "node:assert/strict";
import { describe, test, vi } from "vitest";

import type { EmailIntent, PurposeBoundActionReference } from "@/contracts/email";
import { createFakeEmailOutbox } from "@/features/email/__fixtures__/fake-email-outbox";
import { createEmailIntentEnqueuer } from "@/features/email/public";

import { createBetterAuthNotificationBridge } from "../server/better-auth-notification-bridge";
import type {
  AuthEmailIntentDraft,
  AuthSecurityEmailKind,
  AuthSecurityTransaction,
} from "../server/ports";

vi.mock("server-only", () => ({}));

const NOW = new Date("2026-08-29T12:00:00.000Z");
const EXPIRES_AT = new Date("2026-08-29T13:00:00.000Z");

function canonicalIntent<Kind extends AuthSecurityEmailKind>(
  draft: AuthEmailIntentDraft<Kind>,
): EmailIntent {
  return {
    id: "01234567-89ab-4def-8abc-0123456789ab",
    kind: draft.kind,
    recipient: draft.recipient,
    locale: draft.locale,
    occurredAt: draft.occurredAt.toISOString(),
    ...(draft.expiresAt === undefined ? {} : { expiresAt: draft.expiresAt.toISOString() }),
    ...(draft.action === undefined ? {} : { action: draft.action }),
    dedupeKeyDigest: "a".repeat(64),
    presentation: draft.presentation,
  } as EmailIntent;
}

function harness(input: Readonly<{ failEnqueue?: boolean; omitDisplayName?: boolean }> = {}) {
  const events: string[] = [];
  const grants: Array<Readonly<{ purpose: string; secret: string }>> = [];
  const outbox = createFakeEmailOutbox();
  const baseEnqueue = createEmailIntentEnqueuer(outbox);

  const transaction = {
    grants: {
      async create(
        grant: Readonly<{
          purpose: string;
          userId: string;
          secret: string;
          expiresAt: Date;
        }>,
      ): Promise<PurposeBoundActionReference> {
        events.push("grant");
        grants.push(grant);
        return {
          purpose: grant.purpose,
          referenceId: "opaque_action_reference_1",
          expiresAt: grant.expiresAt.toISOString(),
        } as PurposeBoundActionReference;
      },
    },
    async createSecurityEventReference() {
      events.push("event-reference");
      return "security_event_1";
    },
    async createEmailIntent<Kind extends AuthSecurityEmailKind>(draft: AuthEmailIntentDraft<Kind>) {
      events.push("intent");
      return canonicalIntent(draft);
    },
    async enqueueEmailIntent(intent: EmailIntent) {
      events.push("enqueue");
      if (input.failEnqueue) throw new Error("synthetic outbox failure");
      return baseEnqueue(intent);
    },
  } as unknown as AuthSecurityTransaction;

  const bridge = createBetterAuthNotificationBridge({
    security: {
      ceremonies: {} as never,
      freshAuthProofs: {
        async resolve() {
          return null;
        },
      },
      async transaction<Value>(work: (value: AuthSecurityTransaction) => Promise<Value>) {
        events.push("transaction-begin");
        const value = await work(transaction);
        events.push("transaction-commit");
        return value;
      },
    },
    recipients: {
      async resolve() {
        return {
          address: "person@example.com",
          ...(input.omitDisplayName ? {} : { displayName: "Person" }),
          locale: "en-GB",
        };
      },
    },
    organisations: {
      async organisationInvitationRequested() {
        events.push("organisation-delegated");
      },
    },
    now: () => NOW,
  });

  return { bridge, events, grants, outbox };
}

describe("transaction-bound authentication email intents", () => {
  test("persists the one-time grant and verification intent before commit", async () => {
    const state = harness();
    await state.bridge.verificationRequested({
      user: { id: "user_1", email: "person@example.com", name: "Person" },
      token: "raw-better-auth-token",
      expiresAt: EXPIRES_AT,
    });

    assert.deepEqual(state.events, [
      "transaction-begin",
      "grant",
      "event-reference",
      "intent",
      "enqueue",
      "transaction-commit",
    ]);
    assert.deepEqual(state.grants, [
      {
        purpose: "verify_email",
        userId: "user_1",
        secret: "raw-better-auth-token",
        expiresAt: EXPIRES_AT,
      },
    ]);
    const [intent] = state.outbox.intents();
    assert.equal(intent?.kind, "verification_requested");
    assert.equal(intent?.action?.referenceId, "opaque_action_reference_1");
    assert.equal(JSON.stringify(intent).includes("raw-better-auth-token"), false);
  });

  test("does not report a commit when the transaction-scoped outbox rejects", async () => {
    const state = harness({ failEnqueue: true });
    await assert.rejects(() =>
      state.bridge.passwordResetRequested({
        user: { id: "user_1", email: "person@example.com", name: "Person" },
        token: "raw-reset-token",
        expiresAt: EXPIRES_AT,
      }),
    );
    assert.equal(state.events.includes("transaction-commit"), false);
  });

  test("delegates organisation invitation atomicity to W15", async () => {
    const state = harness();
    await state.bridge.organisationInvitationRequested({
      invitationId: "invitation_1",
      organisationId: "organisation_1",
      recipientEmail: "invitee@example.com",
      inviterUserId: "user_1",
      role: "member",
      expiresAt: EXPIRES_AT,
    });
    assert.deepEqual(state.events, ["organisation-delegated"]);
  });

  test("enqueues completion and email-change intents without provider details", async () => {
    const completedState = harness({ omitDisplayName: true });
    const changeState = harness({ omitDisplayName: true });
    const user = { id: "user_1", email: "person@example.com", name: "Person" };
    await completedState.bridge.passwordResetCompleted({ user });
    await changeState.bridge.emailChangeRequested({
      user,
      newEmail: "new@example.com",
      token: "raw-email-change-token",
      expiresAt: EXPIRES_AT,
    });

    const [completed] = completedState.outbox.intents();
    const [change] = changeState.outbox.intents();
    assert.equal(completed?.kind, "password_reset_completed");
    assert.equal(completed?.recipient.displayName, undefined);
    assert.equal(change?.kind, "email_change_requested");
    assert.deepEqual(change?.presentation, {
      maskedNewEmail: "n••@example.com",
    });
    assert.equal(JSON.stringify(change).includes("raw-email-change-token"), false);
  });
});
