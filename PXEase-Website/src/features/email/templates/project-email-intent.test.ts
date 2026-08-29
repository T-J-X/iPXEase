// cspell:words Miyuki
import type { EmailIntent } from "@/contracts/email";
import { describe, expect, it } from "vitest";

import { testOnlyCanonicalString } from "../__fixtures__/canonical-email-contract";
import { createEmailLinkBuilder } from "../links/safe-email-links";
import { renderEmail } from "../render/render-email";
import {
  EmailIntentProjectionError,
  projectEmailIntent,
  type EmailIntentRendererDependencies,
} from "./project-email-intent";

const now = new Date("2026-08-29T09:00:00.000Z");
const issuedAt = new Date("2026-08-29T08:55:00.000Z");
const token = "resolved_only_token_0123456789abcdef0123456789abcdef";
const occurredAt = testOnlyCanonicalString<EmailIntent["occurredAt"]>("2026-08-29T09:00:00.000Z");
const expiresAt = testOnlyCanonicalString<EmailIntent["occurredAt"]>("2026-08-29T09:25:00.000Z");
const dedupeKeyDigest = testOnlyCanonicalString<EmailIntent["dedupeKeyDigest"]>("a".repeat(64));
const locale = testOnlyCanonicalString<EmailIntent["locale"]>("en-GB");
const intentId = (value: string) => testOnlyCanonicalString<EmailIntent["id"]>(value);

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
  it("resolves an opaque action reference only while projecting the email", async () => {
    const resolvedReferenceIds: string[] = [];
    const intent = {
      id: intentId("0198f5ab-cc80-7000-8000-000000000001"),
      kind: "verification_requested",
      recipient: { address: "recipient@example.invalid", displayName: "李 Miyuki García" },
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

  it("omits existence-sensitive security presentation and recipient address", async () => {
    const intent = {
      id: intentId("0198f5ab-cc80-7000-8000-000000000003"),
      kind: "password_changed",
      recipient: { address: "private-recipient@example.invalid", displayName: "Miyuki García" },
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
      recipient: { address: "recipient@example.invalid", displayName: "Miyuki García" },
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
