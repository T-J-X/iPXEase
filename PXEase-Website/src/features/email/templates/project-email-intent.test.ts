// cspell:words Miyuki
import {
  EMAIL_INTENT_KINDS,
  type EmailIntent,
  type EmailPresentationByKind,
  type PurposeBoundActionReference,
} from "@/contracts/email";
import { describe, expect, it } from "vitest";

import { testOnlyCanonicalString } from "../__fixtures__/canonical-email-contract";
import { createEmailLinkBuilder } from "../links/safe-email-links";
import { renderEmail } from "../render/render-email";
import {
  createEmailIntentRenderer,
  EmailIntentProjectionError,
  projectEmailIntent,
  type EmailIntentRendererDependencies,
} from "./project-email-intent";
import { templateIdForIntent } from "./intent-template-map";

const now = new Date("2026-08-29T09:00:00.000Z");
const issuedAt = new Date("2026-08-29T08:55:00.000Z");
const token = "resolved_only_token_0123456789abcdef0123456789abcdef";
const occurredAt = testOnlyCanonicalString<EmailIntent["occurredAt"]>("2026-08-29T09:00:00.000Z");
const expiresAt = testOnlyCanonicalString<EmailIntent["occurredAt"]>("2026-08-29T09:25:00.000Z");
const actionExpiresAt = testOnlyCanonicalString<EmailIntent["occurredAt"]>(
  "2026-08-29T09:05:00.000Z",
);
const dedupeKeyDigest = testOnlyCanonicalString<EmailIntent["dedupeKeyDigest"]>("a".repeat(64));
const locale = testOnlyCanonicalString<EmailIntent["locale"]>("en-GB");
const intentId = (value: string) => testOnlyCanonicalString<EmailIntent["id"]>(value);

const presentationByKind = {
  verification_requested: { requestedFrom: "private request origin" },
  password_reset_requested: { deviceLabel: "Private Mac" },
  password_reset_completed: { deviceLabel: "Private Mac" },
  password_changed: { deviceLabel: "Private Mac" },
  email_change_requested: { maskedNewEmail: "m***@example.invalid" },
  email_change_completed: {
    maskedOldEmail: "o***@example.invalid",
    maskedNewEmail: "n***@example.invalid",
  },
  passkey_added: { passkeyName: "Private passkey" },
  passkey_removed: { passkeyName: "Private passkey" },
  mfa_enabled: { method: "authenticator_app" },
  mfa_disabled: { method: "authenticator_app" },
  recovery_codes_regenerated: { remainingCount: 8 },
  recovery_code_used: { remainingCount: 7 },
  suspicious_sign_in: { approximateLocation: "Private location" },
  sessions_revoked: { revokedCount: 3 },
  organisation_invitation_created: {
    organisationDisplayName: "Private organisation",
    inviterDisplayName: "Private inviter",
    roleLabel: "Private role",
  },
  organisation_invitation_accepted: {
    organisationDisplayName: "Private organisation",
    memberDisplayName: "Private member",
  },
  organisation_invitation_revoked: {
    organisationDisplayName: "Private organisation",
  },
  organisation_member_role_changed: {
    organisationDisplayName: "Private organisation",
    roleLabel: "Private role",
  },
  organisation_member_removed: {
    organisationDisplayName: "Private organisation",
  },
  organisation_ownership_transferred: {
    organisationDisplayName: "Private organisation",
    recipientRole: "new_owner",
  },
  purchase_confirmed: {
    planName: "IPXEase Single Mac",
    totalDisplay: "£49.00",
    receiptAvailable: true,
  },
  provisioning_delayed: {
    planName: "IPXEase Single Mac",
    statusReference: "PROVISION-42",
  },
  provisioning_completed: { planName: "IPXEase Single Mac" },
  renewal_upcoming: {
    planName: "IPXEase Single Mac",
    renewalDate: "29 September 2026",
    totalDisplay: "£49.00",
  },
  renewal_completed: { planName: "IPXEase Single Mac", totalDisplay: "£49.00" },
  past_due: { planName: "IPXEase Single Mac", retryDate: "30 August 2026" },
  cancellation_scheduled: {
    planName: "IPXEase Single Mac",
    accessEndsOn: "29 September 2026",
  },
  cancellation_completed: {
    planName: "IPXEase Single Mac",
    accessEndedOn: "29 August 2026",
  },
  refund: { planName: "IPXEase Single Mac", amountDisplay: "£49.00" },
  licence_rotated: {
    planName: "IPXEase Single Mac",
    maskedLicence: "IPX-••••-42",
  },
  licence_revoked: {
    planName: "IPXEase Single Mac",
    maskedLicence: "IPX-••••-42",
  },
  device_activated: { deviceLabel: "Private Mac", platform: "macOS" },
  device_deactivated: { deviceLabel: "Private Mac", platform: "macOS" },
  release_available: { version: "1.2.3", minimumMacOS: "macOS 15" },
  download_ready: {
    version: "1.2.3",
    fileName: "IPXEase-1.2.3.pkg",
    sizeDisplay: "42 MB",
  },
  release_recalled: { version: "1.2.3", publicNoticeReference: "NOTICE-42" },
  support_acknowledgement: {
    supportReference: "SUPPORT-2026-0042",
    categoryLabel: "Private support category",
  },
  marketing_double_opt_in: { preferenceLabel: "Release updates" },
  marketing_preference_confirmation: {
    preferenceLabel: "Release updates",
    enabled: true,
  },
} as const satisfies EmailPresentationByKind;

const actionByKind: Partial<Readonly<Record<EmailIntent["kind"], PurposeBoundActionReference>>> = {
  verification_requested: {
    purpose: "verify_email",
    referenceId: "verification_requested-reference",
    expiresAt: actionExpiresAt,
  },
  password_reset_requested: {
    purpose: "reset_password",
    referenceId: "password_reset_requested-reference",
    expiresAt: actionExpiresAt,
  },
  email_change_requested: {
    purpose: "confirm_email_change",
    referenceId: "email_change_requested-reference",
    expiresAt: actionExpiresAt,
  },
  organisation_invitation_created: {
    purpose: "accept_organisation_invitation",
    referenceId: "organisation_invitation_created-reference",
    expiresAt: actionExpiresAt,
  },
  download_ready: {
    purpose: "download_release",
    referenceId: "download_ready-reference",
    expiresAt: actionExpiresAt,
  },
  marketing_double_opt_in: {
    purpose: "confirm_marketing_opt_in",
    referenceId: "marketing_double_opt_in-reference",
    expiresAt: actionExpiresAt,
  },
};

function intentForKind<Kind extends EmailIntent["kind"]>(
  kind: Kind,
): Extract<EmailIntent, { readonly kind: Kind }> {
  const action = actionByKind[kind];
  const fixture = {
    id: intentId("0198f5ab-cc80-7000-8000-000000000099"),
    kind,
    recipient: {
      address: "private-recipient@example.invalid",
      displayName: "Miyuki García",
    },
    locale,
    occurredAt,
    ...(action === undefined ? {} : { action, expiresAt: action.expiresAt }),
    dedupeKeyDigest,
    presentation: presentationByKind[kind],
  };

  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- The exhaustive producer map above preserves the kind/presentation correlation for this synthetic fixture.
  return fixture as unknown as Extract<EmailIntent, { readonly kind: Kind }>;
}

function dependencies(resolvedReferenceIds: string[] = []): EmailIntentRendererDependencies {
  const origin = "https://account.example.invalid";
  return {
    actions: {
      async resolve(reference) {
        resolvedReferenceIds.push(reference.referenceId);
        return { token, issuedAt };
      },
    },
    clock: { now: () => now },
    links: createEmailLinkBuilder({
      canonicalOrigin: origin,
      allowedOrigins: [origin],
      actionPaths: {
        verify_email: "/auth/verify-email",
        reset_password: "/auth/reset-password",
        confirm_email_change: "/auth/confirm-email-change",
        accept_organisation_invitation: "/account/organisation/invitations/accept",
        manage_billing: "/account/billing/manage",
        download_release: "/account/downloads/authorise",
        confirm_marketing_opt_in: "/email/preferences/confirm",
      },
      navigationPaths: {
        account_billing: "/account/billing",
        account_devices: "/account/devices",
        account_downloads: "/account/downloads",
        account_licences: "/account/licences",
        account_organisation: "/account/organisation",
        account_security: "/account/security",
        marketing_preferences: "/account/email-preferences",
        release_notes: "/release-notes/current",
        support: "/support",
      },
    }),
  };
}

describe("canonical email intent projection", () => {
  it("projects every canonical producer kind to the matching render request", async () => {
    const resolvedReferenceIds: string[] = [];
    const projections = await Promise.all(
      EMAIL_INTENT_KINDS.map(async (kind) => {
        const intent = intentForKind(kind);
        const projected = await projectEmailIntent(intent, dependencies(resolvedReferenceIds));
        return { intent, projected };
      }),
    );

    for (const { intent, projected } of projections) {
      expect(projected.templateId).toBe(templateIdForIntent(intent));
      expect(JSON.stringify(projected)).not.toContain(intent.recipient.address);
    }

    expect(resolvedReferenceIds).toEqual([
      "verification_requested-reference",
      "password_reset_requested-reference",
      "email_change_requested-reference",
      "organisation_invitation_created-reference",
      "download_ready-reference",
      "marketing_double_opt_in-reference",
    ]);
  });

  it("renders through the canonical intent renderer boundary", async () => {
    const renderIntent = createEmailIntentRenderer(dependencies());

    await expect(renderIntent(intentForKind("support_acknowledgement"))).resolves.toMatchObject({
      category: "essential",
      templateId: "support_request_acknowledged",
      text: expect.stringContaining("SUPPORT-2026-0042"),
    });
  });

  it("resolves an opaque action reference only while projecting the email", async () => {
    const resolvedReferenceIds: string[] = [];
    const intent = {
      id: intentId("0198f5ab-cc80-7000-8000-000000000001"),
      kind: "verification_requested",
      recipient: {
        address: "recipient@example.invalid",
        displayName: "李 Miyuki García",
      },
      locale,
      occurredAt,
      expiresAt,
      action: {
        purpose: "verify_email",
        referenceId: "action-reference-1",
        expiresAt,
      },
      dedupeKeyDigest,
      presentation: { requestedFrom: "private network detail" },
    } as const satisfies EmailIntent;

    const projected = await projectEmailIntent(intent, dependencies(resolvedReferenceIds));

    expect(projected.templateId).toBe("email_verification_requested");
    if (projected.templateId !== "email_verification_requested") {
      throw new Error("Unexpected projected template.");
    }
    const actionUrl = new URL(projected.payload.actionUrl);
    expect(actionUrl.origin).toBe("https://account.example.invalid");
    expect([...actionUrl.searchParams.keys()]).toEqual(["token"]);
    expect(actionUrl.searchParams.get("token")).toBe(token);
    expect(resolvedReferenceIds).toEqual(["action-reference-1"]);
  });

  it("rejects an action reference whose purpose does not match its intent", async () => {
    const intent = {
      id: intentId("0198f5ab-cc80-7000-8000-000000000002"),
      kind: "verification_requested",
      recipient: { address: "recipient@example.invalid" },
      locale,
      occurredAt,
      expiresAt,
      action: {
        purpose: "reset_password",
        referenceId: "wrong-purpose-reference",
        expiresAt,
      },
      dedupeKeyDigest,
      presentation: {},
    } as const satisfies EmailIntent;

    await expect(projectEmailIntent(intent, dependencies())).rejects.toBeInstanceOf(
      EmailIntentProjectionError,
    );
  });

  it("rejects a missing action reference and malformed canonical timestamps", async () => {
    const { action: _action, ...withoutAction } = intentForKind("verification_requested");
    await expect(
      Reflect.apply(projectEmailIntent, undefined, [withoutAction, dependencies()]),
    ).rejects.toThrow(/purpose-bound action reference is missing/iu);

    await expect(
      projectEmailIntent(
        {
          ...intentForKind("password_changed"),
          occurredAt: testOnlyCanonicalString<EmailIntent["occurredAt"]>("not-a-timestamp"),
        },
        dependencies(),
      ),
    ).rejects.toThrow(/email timestamp.*canonical ISO/iu);

    await expect(
      projectEmailIntent(
        {
          ...intentForKind("verification_requested"),
          action: {
            purpose: "verify_email",
            referenceId: "malformed-expiry-reference",
            expiresAt: testOnlyCanonicalString<EmailIntent["occurredAt"]>("not-a-timestamp"),
          },
        },
        dependencies(),
      ),
    ).rejects.toThrow(/action expiry.*canonical ISO/iu);
  });

  it("fails closed on an unsupported runtime discriminant", async () => {
    const unsupported = {
      ...intentForKind("password_changed"),
      kind: "unexpected_kind",
    };

    await expect(
      Reflect.apply(projectEmailIntent, undefined, [unsupported, dependencies()]),
    ).rejects.toThrow(/unsupported email intent/iu);
  });

  it("omits existence-sensitive security presentation and recipient address", async () => {
    const intent = {
      id: intentId("0198f5ab-cc80-7000-8000-000000000003"),
      kind: "password_changed",
      recipient: {
        address: "private-recipient@example.invalid",
        displayName: "Miyuki García",
      },
      locale,
      occurredAt,
      dedupeKeyDigest,
      presentation: {
        deviceLabel: "Private Studio Mac",
        approximateLocation: "Secret Location",
      },
    } as const satisfies EmailIntent;

    const rendered = await renderEmail(await projectEmailIntent(intent, dependencies()));
    const content = `${rendered.subject}\n${rendered.preheader}\n${rendered.text}\n${rendered.html}`;

    expect(content).toContain("Miyuki García");
    expect(content).not.toContain("private-recipient@example.invalid");
    expect(content).not.toContain("Private Studio Mac");
    expect(content).not.toContain("Secret Location");
  });

  it("keeps support acknowledgement output to its opaque reference", async () => {
    const intent = {
      id: intentId("0198f5ab-cc80-7000-8000-000000000004"),
      kind: "support_acknowledgement",
      recipient: { address: "recipient@example.invalid" },
      locale,
      occurredAt,
      dedupeKeyDigest,
      presentation: {
        supportReference: "SUPPORT-2026-0042",
        categoryLabel: "Private account recovery category",
      },
    } as const satisfies EmailIntent;

    const rendered = await renderEmail(await projectEmailIntent(intent, dependencies()));
    const content = `${rendered.subject}\n${rendered.preheader}\n${rendered.text}\n${rendered.html}`;

    expect(content).toContain("SUPPORT-2026-0042");
    expect(content).not.toContain("Private account recovery category");
  });

  it("omits private organisation and role labels from access-change email", async () => {
    const intent = {
      id: intentId("0198f5ab-cc80-7000-8000-000000000005"),
      kind: "organisation_member_role_changed",
      recipient: {
        address: "recipient@example.invalid",
        displayName: "Miyuki García",
      },
      locale,
      occurredAt,
      dedupeKeyDigest,
      presentation: {
        organisationDisplayName: "Private Research Tenant",
        roleLabel: "Confidential Billing Administrator",
      },
    } as const satisfies EmailIntent;

    const rendered = await renderEmail(await projectEmailIntent(intent, dependencies()));
    const content = `${rendered.subject}\n${rendered.preheader}\n${rendered.text}\n${rendered.html}`;

    expect(content).toContain("Organisation role changed");
    expect(content).not.toContain("Private Research Tenant");
    expect(content).not.toContain("Confidential Billing Administrator");
  });
});
