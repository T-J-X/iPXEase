import { z } from "zod";

import type { OpaqueReference } from "@/contracts/shared";
import { REDACTION_MARKERS, redactText } from "@/lib/security/redact";
import type { SafeFieldErrorCode } from "@/lib/security/safe-problem";

import {
  SUPPORT_CONSENT_VERSION,
  SUPPORT_FORM_FIELDS,
  SUPPORT_TOPICS,
  type SupportFieldErrors,
  type SupportFormField,
  type SupportSubmissionInput,
} from "./types";

export const SUPPORT_MESSAGE_MAX_CHARACTERS = 4_000;
export const SUPPORT_FORM_MAX_BYTES = 16_384;

const FRAMEWORK_FIELD_PREFIX = "$ACTION_";
const FORM_ENTRY_NAMES = new Set([
  "name",
  "email",
  "topic",
  "message",
  "consent",
  "company",
  "idempotencyKey",
]);

const OPAQUE_IDEMPOTENCY_KEY = /^[A-Za-z0-9_-]{20,128}$/u;

function hasUnsupportedControlCharacter(value: string): boolean {
  for (const character of value) {
    const codePoint = character.codePointAt(0);
    if (
      codePoint !== undefined &&
      (codePoint <= 8 ||
        codePoint === 11 ||
        codePoint === 12 ||
        (codePoint >= 14 && codePoint <= 31) ||
        codePoint === 127)
    ) {
      return true;
    }
  }
  return false;
}

const plainTextSchema = z.string().refine((value) => !hasUnsupportedControlCharacter(value), {
  message: "Remove unsupported control characters.",
});

const opaqueReferenceSchema = z.custom<OpaqueReference>(
  (value) => typeof value === "string" && OPAQUE_IDEMPOTENCY_KEY.test(value),
  "Refresh the form and try again.",
);

const supportFormSchema = z
  .object({
    name: plainTextSchema.trim().max(80, "Use 80 characters or fewer for your name."),
    email: z
      .string()
      .trim()
      .min(1, "Enter your email address.")
      .max(254, "Use an email address with 254 characters or fewer.")
      .email("Enter a valid email address."),
    topic: z.enum(SUPPORT_TOPICS, {
      error: "Choose what you need help with.",
    }),
    message: plainTextSchema
      .transform((value) => value.replace(/\r\n?/gu, "\n").trim())
      .pipe(
        z
          .string()
          .min(20, "Describe the issue in at least 20 characters.")
          .max(
            SUPPORT_MESSAGE_MAX_CHARACTERS,
            `Keep the message to ${SUPPORT_MESSAGE_MAX_CHARACTERS.toLocaleString("en-GB")} characters or fewer.`,
          ),
      ),
    consent: z.literal(SUPPORT_CONSENT_VERSION, {
      error: "Confirm that IPXEase may use these details to answer this request.",
    }),
    company: z.string().max(200),
    idempotencyKey: opaqueReferenceSchema,
  })
  .strict();

export type SupportFormValidationResult =
  | Readonly<{ success: true; data: SupportSubmissionInput }>
  | Readonly<{ success: false; fieldErrors: SupportFieldErrors }>;

function invalid(field: SupportFormField, code: SafeFieldErrorCode): SupportFormValidationResult {
  return Object.freeze({
    success: false,
    fieldErrors: Object.freeze({ [field]: Object.freeze([code]) }),
  });
}

function payloadSize(formData: FormData): number {
  const encoder = new TextEncoder();
  let bytes = 0;

  for (const [name, value] of formData.entries()) {
    bytes += encoder.encode(name).byteLength;
    if (typeof value === "string") {
      bytes += encoder.encode(value).byteLength;
    }
  }

  return bytes;
}

function hasBinaryEntry(formData: FormData): boolean {
  for (const value of formData.values()) {
    if (typeof value !== "string") return true;
  }
  return false;
}

function hasUnexpectedField(formData: FormData): boolean {
  for (const name of formData.keys()) {
    if (!FORM_ENTRY_NAMES.has(name) && !name.startsWith(FRAMEWORK_FIELD_PREFIX)) {
      return true;
    }
  }
  return false;
}

function readSingleString(formData: FormData, name: string): string | undefined {
  const entries = formData.getAll(name);
  if (entries.length > 1 || entries.some((entry) => typeof entry !== "string")) {
    return undefined;
  }
  const value = entries[0];
  return typeof value === "string" ? value : "";
}

function duplicateExpectedField(formData: FormData): SupportFormField | undefined {
  const fields = ["name", "email", "topic", "message", "consent"] as const;
  const duplicate = fields.find((field) => formData.getAll(field).length > 1);
  if (duplicate) return duplicate;
  return formData.getAll("company").length > 1 || formData.getAll("idempotencyKey").length > 1
    ? "form"
    : undefined;
}

function containsUnnecessarySensitiveText(value: string): boolean {
  const redacted = redactText(value, SUPPORT_MESSAGE_MAX_CHARACTERS * 2);
  return redacted.includes(REDACTION_MARKERS.secret) || redacted.includes(REDACTION_MARKERS.email);
}

function isSupportFormField(value: unknown): value is SupportFormField {
  return typeof value === "string" && SUPPORT_FORM_FIELDS.some((candidate) => candidate === value);
}

function toFieldErrors(error: z.ZodError): SupportFieldErrors {
  const errors: Partial<Record<SupportFormField, SafeFieldErrorCode[]>> = {};

  for (const issue of error.issues) {
    const field = issue.path[0];
    if (!isSupportFormField(field)) {
      (errors.form ??= []).push("invalid");
      continue;
    }
    const code: SafeFieldErrorCode =
      issue.code === "too_big"
        ? "too_long"
        : issue.code === "too_small"
          ? field === "message"
            ? "too_short"
            : "required"
          : issue.code === "custom"
            ? "unsupported"
            : issue.code === "invalid_value" && (field === "topic" || field === "consent")
              ? "required"
              : "invalid";
    (errors[field] ??= []).push(code);
  }

  return Object.freeze(
    Object.fromEntries(
      Object.entries(errors).map(([field, messages]) => [field, Object.freeze(messages)]),
    ),
  );
}

/**
 * Parses only the allowlisted support fields. React's private $ACTION_ fields
 * are ignored, but still count towards the application payload ceiling.
 *
 * ASVS 2.2.1/2.2.2: positive validation is repeated at the trusted boundary.
 * ASVS 5.1.1/5.2.1: launch accepts no files and bounds the complete payload.
 * ASVS 15.3.3/15.3.7: duplicate and unexpected fields cannot mass-assign data.
 */
export function validateSupportFormData(formData: FormData): SupportFormValidationResult {
  if (hasBinaryEntry(formData)) {
    return invalid("form", "unsupported");
  }

  if (payloadSize(formData) > SUPPORT_FORM_MAX_BYTES) {
    return invalid("form", "too_long");
  }

  if (hasUnexpectedField(formData)) {
    return invalid("form", "unsupported");
  }

  const duplicate = duplicateExpectedField(formData);
  if (duplicate) {
    return invalid(duplicate, "invalid");
  }

  const parsed = supportFormSchema.safeParse({
    name: readSingleString(formData, "name") ?? "",
    email: readSingleString(formData, "email") ?? "",
    topic: readSingleString(formData, "topic") ?? "",
    message: readSingleString(formData, "message") ?? "",
    consent: readSingleString(formData, "consent") ?? "",
    company: readSingleString(formData, "company") ?? "",
    idempotencyKey: readSingleString(formData, "idempotencyKey") ?? "",
  });

  if (!parsed.success) {
    return Object.freeze({
      success: false,
      fieldErrors: toFieldErrors(parsed.error),
    });
  }

  if (containsUnnecessarySensitiveText(parsed.data.message)) {
    return invalid("message", "unsupported");
  }

  return Object.freeze({
    success: true,
    data: Object.freeze({
      idempotencyKey: parsed.data.idempotencyKey,
      ...(parsed.data.name ? { name: parsed.data.name } : {}),
      email: parsed.data.email,
      topic: parsed.data.topic,
      message: parsed.data.message,
      consentVersion: parsed.data.consent,
      honeypotTriggered: parsed.data.company.length > 0,
    }),
  });
}
