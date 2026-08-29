import type {
  OrganisationAggregateVersion,
  OrganisationConsequenceRevision,
} from "@/contracts/organisations";

import {
  isAssignableOrganisationRole,
  ORGANISATION_ACTIVE_MAC_LIMIT_CEILING,
  ORGANISATION_ACTIVE_MAC_LIMIT_FLOOR,
  ORGANISATION_MEMBER_LIMIT_CEILING,
  ORGANISATION_MEMBER_LIMIT_FLOOR,
} from "./policy";
import type { AssignableOrganisationRole } from "../public/types";

export interface ValidationIssue {
  readonly field: string;
  readonly message: string;
}

export type ValidationResult<T> =
  Readonly<{ ok: true; value: T }> | Readonly<{ ok: false; issues: readonly ValidationIssue[] }>;

const OPAQUE_ID_PATTERN = /^[A-Za-z0-9_-]+$/;
const BILLING_HISTORY_REFERENCE_PATTERN = /^[A-Za-z0-9_-]{8,160}$/;
const INVITATION_ACTION_REFERENCE_PATTERN = /^[A-Za-z0-9._~-]+={0,2}$/u;
const IDEMPOTENCY_KEY_PATTERN =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const ORGANISATION_SLUG_PATTERN = /^[a-z0-9]+(?:-[a-z0-9]+)*$/;
const EMAIL_ADDRESS_PATTERN = /^[^\s@]+@[^\s@]+\.[^\s@]+$/u;

export function validateOpaqueId(field: string, value: string): ValidationResult<string> {
  const normalized = value.trim();
  if (normalized.length < 1 || normalized.length > 128 || !OPAQUE_ID_PATTERN.test(normalized)) {
    return {
      ok: false,
      issues: [{ field, message: "Choose a valid record and try again." }],
    };
  }
  return { ok: true, value: normalized };
}

export function validateBillingHistoryReference(value: string): ValidationResult<string> {
  if (!BILLING_HISTORY_REFERENCE_PATTERN.test(value)) {
    return {
      ok: false,
      issues: [
        {
          field: "reference",
          message: "Choose a valid billing record and try again.",
        },
      ],
    };
  }
  return { ok: true, value };
}

/** Uses W19's token alphabet and the bounded W13/W05 action-reference range. */
export function validateInvitationActionReference(
  field: string,
  value: string,
): ValidationResult<string> {
  if (value.length < 32 || value.length > 200 || !INVITATION_ACTION_REFERENCE_PATTERN.test(value)) {
    return {
      ok: false,
      issues: [{ field, message: "This invitation is unavailable." }],
    };
  }
  return { ok: true, value };
}

export function validateIdempotencyKey(value: string): ValidationResult<string> {
  const normalized = value.trim();
  if (!IDEMPOTENCY_KEY_PATTERN.test(normalized)) {
    return {
      ok: false,
      issues: [
        {
          field: "form",
          message: "This form expired. Refresh the page and try again.",
        },
      ],
    };
  }
  return { ok: true, value: normalized.toLowerCase() };
}

export function validateOrganisationName(value: string): ValidationResult<string> {
  const normalized = value.trim().replace(/\s+/g, " ");
  if (normalized.length < 2 || normalized.length > 120) {
    return {
      ok: false,
      issues: [
        {
          field: "name",
          message: "Enter an organisation name between 2 and 120 characters.",
        },
      ],
    };
  }
  return { ok: true, value: normalized };
}

export function validateOrganisationSlug(value: string): ValidationResult<string> {
  const normalized = value.trim().toLowerCase();
  if (
    normalized.length < 3 ||
    normalized.length > 64 ||
    !ORGANISATION_SLUG_PATTERN.test(normalized)
  ) {
    return {
      ok: false,
      issues: [
        {
          field: "slug",
          message: "Use 3–64 lowercase letters, numbers, and single hyphens.",
        },
      ],
    };
  }
  return { ok: true, value: normalized };
}

export function validateEmailAddress(value: string): ValidationResult<string> {
  const normalized = value.trim().toLowerCase();
  const at = normalized.lastIndexOf("@");
  const local = normalized.slice(0, at);
  const domain = normalized.slice(at + 1);
  const domainLabels = domain.split(".");
  if (
    normalized.length > 320 ||
    at < 1 ||
    local.length > 64 ||
    domain.length < 3 ||
    domain.length > 255 ||
    !EMAIL_ADDRESS_PATTERN.test(normalized) ||
    local.startsWith(".") ||
    local.endsWith(".") ||
    local.includes("..") ||
    domain.startsWith(".") ||
    domain.endsWith(".") ||
    domain.includes("..") ||
    domainLabels.some(
      (label) => label.length > 63 || !/^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?$/.test(label),
    )
  ) {
    return {
      ok: false,
      issues: [{ field: "email", message: "Enter a valid email address." }],
    };
  }
  return { ok: true, value: normalized };
}

export function validateAssignableRole(
  value: string,
): ValidationResult<AssignableOrganisationRole> {
  if (!isAssignableOrganisationRole(value)) {
    return {
      ok: false,
      issues: [
        {
          field: "role",
          message: "Choose admin, billing, or member.",
        },
      ],
    };
  }
  return { ok: true, value };
}

function validateRevision(field: string, value: string): ValidationResult<string> {
  if (!/^(0|[1-9][0-9]*)$/.test(value) || value.length > 64) {
    return {
      ok: false,
      issues: [
        {
          field,
          message: "This page is out of date. Refresh it and try again.",
        },
      ],
    };
  }
  return { ok: true, value };
}

function isAggregateVersion(value: string): value is OrganisationAggregateVersion {
  return /^(0|[1-9][0-9]*)$/.test(value) && value.length <= 64;
}

function isConsequenceRevision(value: string): value is OrganisationConsequenceRevision {
  return /^(0|[1-9][0-9]*)$/.test(value) && value.length <= 64;
}

export function validateAggregateVersion(
  value: string,
): ValidationResult<OrganisationAggregateVersion> {
  const result = validateRevision("expectedAggregateVersion", value);
  if (!result.ok) return result;
  if (!isAggregateVersion(result.value)) {
    throw new Error("Validated aggregate revision invariant failed.");
  }
  return { ok: true, value: result.value };
}

export function validateConsequenceRevision(
  value: string,
): ValidationResult<OrganisationConsequenceRevision> {
  const result = validateRevision("expectedConsequenceRevision", value);
  if (!result.ok) return result;
  if (!isConsequenceRevision(result.value)) {
    throw new Error("Validated consequence revision invariant failed.");
  }
  return { ok: true, value: result.value };
}

export function validatePlanLimits(input: {
  memberLimit: number;
  activeMacLimit: number;
}): ValidationResult<typeof input> {
  const issues: ValidationIssue[] = [];
  if (
    !Number.isSafeInteger(input.memberLimit) ||
    input.memberLimit < ORGANISATION_MEMBER_LIMIT_FLOOR ||
    input.memberLimit > ORGANISATION_MEMBER_LIMIT_CEILING
  ) {
    issues.push({ field: "memberLimit", message: "Invalid member limit." });
  }
  if (
    !Number.isSafeInteger(input.activeMacLimit) ||
    input.activeMacLimit < ORGANISATION_ACTIVE_MAC_LIMIT_FLOOR ||
    input.activeMacLimit > ORGANISATION_ACTIVE_MAC_LIMIT_CEILING
  ) {
    issues.push({
      field: "activeMacLimit",
      message: "Invalid active Mac limit.",
    });
  }
  return issues.length > 0 ? { ok: false, issues } : { ok: true, value: input };
}

export function collectValidation<A>(
  entries: readonly [ValidationResult<A>],
): ValidationResult<readonly [A]>;
export function collectValidation<A, B>(
  entries: readonly [ValidationResult<A>, ValidationResult<B>],
): ValidationResult<readonly [A, B]>;
export function collectValidation<A, B, C>(
  entries: readonly [ValidationResult<A>, ValidationResult<B>, ValidationResult<C>],
): ValidationResult<readonly [A, B, C]>;
export function collectValidation<A, B, C, D>(
  entries: readonly [
    ValidationResult<A>,
    ValidationResult<B>,
    ValidationResult<C>,
    ValidationResult<D>,
  ],
): ValidationResult<readonly [A, B, C, D]>;
export function collectValidation(
  entries: readonly ValidationResult<unknown>[],
): ValidationResult<readonly unknown[]> {
  const values: unknown[] = [];
  const issues: ValidationIssue[] = [];

  for (const result of entries) {
    if (result.ok) {
      values.push(result.value);
    } else {
      issues.push(...result.issues);
    }
  }

  if (issues.length > 0) return { ok: false, issues };

  return { ok: true, value: values };
}
