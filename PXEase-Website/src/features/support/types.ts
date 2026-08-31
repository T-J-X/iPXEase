import type { OpaqueReference } from "@/contracts/shared";
import type { SafeFieldErrorCode, SecurityActionResult } from "@/lib/security/safe-problem";

export const SUPPORT_TOPICS = [
  "account-access",
  "licensing-activation",
  "billing-purchase",
  "release-download",
  "security-concern",
  "other",
] as const;

export type SupportTopic = (typeof SUPPORT_TOPICS)[number];

export const SUPPORT_FORM_FIELDS = [
  "form",
  "name",
  "email",
  "topic",
  "message",
  "consent",
] as const;

export type SupportFormField = (typeof SUPPORT_FORM_FIELDS)[number];

export type SupportFieldErrors = Readonly<
  Partial<Record<SupportFormField, readonly SafeFieldErrorCode[]>>
>;

export interface SupportActionSuccess {
  readonly outcome: "accepted";
  readonly supportReference?: string;
  readonly confirmation: "queued" | "delayed" | "already-recorded";
}

export type SupportActionState =
  Readonly<{ state: "idle" }> | SecurityActionResult<SupportActionSuccess>;

export const INITIAL_SUPPORT_ACTION_STATE: SupportActionState = Object.freeze({
  state: "idle",
});

export interface SupportSubmissionInput {
  readonly idempotencyKey: OpaqueReference;
  readonly name?: string;
  readonly email: string;
  readonly topic: SupportTopic;
  readonly message: string;
  readonly consentVersion: typeof SUPPORT_CONSENT_VERSION;
  readonly honeypotTriggered: boolean;
}

export const SUPPORT_CONSENT_VERSION = "support-contact-v1" as const;
