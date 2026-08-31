import "server-only";

import type { BetterAuthNotificationBridge } from "./better-auth-runtime";
import type {
  AuthEmailIntentDraft,
  AuthSecurityTransaction,
  AuthSecurityUnitOfWork,
} from "./ports";

interface AuthEmailRecipientContext {
  readonly address: string;
  readonly displayName?: string;
  readonly locale: string;
}

export interface AuthEmailRecipientResolver {
  resolve(input: {
    readonly userId: string;
    readonly email: string;
    readonly displayName: string;
  }): Promise<AuthEmailRecipientContext>;
}

function recipient(context: AuthEmailRecipientContext) {
  return Object.freeze({
    address: context.address,
    ...(context.displayName === undefined ? {} : { displayName: context.displayName }),
  });
}

function maskEmail(email: string): string {
  const separator = email.lastIndexOf("@");
  if (separator <= 0 || separator === email.length - 1) return "•••";
  const local = email.slice(0, separator);
  const domain = email.slice(separator + 1);
  return `${local.slice(0, 1)}${"•".repeat(Math.min(3, Math.max(1, local.length - 1)))}@${domain}`;
}

async function enqueue<Kind extends AuthEmailIntentDraft["kind"]>(
  transaction: AuthSecurityTransaction,
  draft: AuthEmailIntentDraft<Kind>,
): Promise<void> {
  const intent = await transaction.createEmailIntent(draft);
  await transaction.enqueueEmailIntent(intent);
}

export function createBetterAuthNotificationBridge(input: {
  readonly security: AuthSecurityUnitOfWork;
  readonly recipients: AuthEmailRecipientResolver;
  /** W15 supplies the invitation transaction; W13 never reimplements it. */
  readonly organisations: Pick<BetterAuthNotificationBridge, "organisationInvitationRequested">;
  readonly now?: () => Date;
}): BetterAuthNotificationBridge {
  const now = input.now ?? (() => new Date());

  const bridge: BetterAuthNotificationBridge = {
    async verificationRequested(event) {
      const resolved = await input.recipients.resolve({
        userId: event.user.id,
        email: event.user.email,
        displayName: event.user.name,
      });
      await input.security.transaction(async (transaction) => {
        const action = await transaction.grants.create({
          purpose: "verify_email",
          userId: event.user.id,
          secret: event.token,
          expiresAt: event.expiresAt,
        });
        await enqueue(transaction, {
          kind: "verification_requested",
          recipient: recipient(resolved),
          locale: resolved.locale,
          occurredAt: now(),
          expiresAt: event.expiresAt,
          action,
          semanticEventReference: await transaction.createSecurityEventReference(),
          presentation: Object.freeze({}),
        });
      });
    },

    async passwordResetRequested(event) {
      const resolved = await input.recipients.resolve({
        userId: event.user.id,
        email: event.user.email,
        displayName: event.user.name,
      });
      await input.security.transaction(async (transaction) => {
        const action = await transaction.grants.create({
          purpose: "reset_password",
          userId: event.user.id,
          secret: event.token,
          expiresAt: event.expiresAt,
        });
        await enqueue(transaction, {
          kind: "password_reset_requested",
          recipient: recipient(resolved),
          locale: resolved.locale,
          occurredAt: now(),
          expiresAt: event.expiresAt,
          action,
          semanticEventReference: await transaction.createSecurityEventReference(),
          presentation: Object.freeze({}),
        });
      });
    },

    async passwordResetCompleted(event) {
      const resolved = await input.recipients.resolve({
        userId: event.user.id,
        email: event.user.email,
        displayName: event.user.name,
      });
      await input.security.transaction(async (transaction) => {
        await enqueue(transaction, {
          kind: "password_reset_completed",
          recipient: recipient(resolved),
          locale: resolved.locale,
          occurredAt: now(),
          semanticEventReference: await transaction.createSecurityEventReference(),
          presentation: Object.freeze({}),
        });
      });
    },

    async emailChangeRequested(event) {
      const resolved = await input.recipients.resolve({
        userId: event.user.id,
        email: event.user.email,
        displayName: event.user.name,
      });
      await input.security.transaction(async (transaction) => {
        const action = await transaction.grants.create({
          purpose: "confirm_email_change",
          userId: event.user.id,
          secret: event.token,
          expiresAt: event.expiresAt,
        });
        await enqueue(transaction, {
          kind: "email_change_requested",
          recipient: recipient(resolved),
          locale: resolved.locale,
          occurredAt: now(),
          expiresAt: event.expiresAt,
          action,
          semanticEventReference: await transaction.createSecurityEventReference(),
          presentation: Object.freeze({
            maskedNewEmail: maskEmail(event.newEmail),
          }),
        });
      });
    },

    organisationInvitationRequested: (event) =>
      input.organisations.organisationInvitationRequested(event),
  };

  return Object.freeze(bridge);
}
