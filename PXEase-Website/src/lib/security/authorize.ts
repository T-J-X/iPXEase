/**
 * Pure, deny-by-default authorisation policy.
 *
 * Authentication adapters must build an AuthorizationPrincipal from the
 * canonical W05/W13 principal on every invocation. This type is a narrow
 * policy input, not a session or database source of truth.
 */

export const ORGANISATION_ROLES = Object.freeze(["owner", "admin", "billing", "member"] as const);

export type OrganisationRole = (typeof ORGANISATION_ROLES)[number];

export const SECURITY_PERMISSIONS = Object.freeze([
  "organisation:create",
  "organisation:read",
  "organisation:update",
  "downloads:read",
  "members:private:read",
  "members:invite",
  "members:remove",
  "members:role:update",
  "invitation:read",
  "invitation:accept",
  "billing:read",
  "billing:manage",
  "licence:read",
  "licence:reveal",
  "licence:rotate",
  "device:read",
  "device:deactivate",
  "organisation:transfer",
  "organisation:delete",
] as const);

export type SecurityPermission = (typeof SECURITY_PERMISSIONS)[number];

export const ORGANISATION_SCOPED_PERMISSIONS = Object.freeze(
  SECURITY_PERMISSIONS.filter(
    (permission) => permission !== "organisation:create" && permission !== "invitation:accept",
  ),
);

export const NATIVE_OAUTH_SCOPES = Object.freeze([
  "account:read",
  "licence:read",
  "licence:validate",
  "licence:activate",
  "device:manage",
] as const);

export type NativeOAuthScope = (typeof NATIVE_OAUTH_SCOPES)[number];

export const ROLE_PERMISSION_MATRIX = Object.freeze({
  owner: ORGANISATION_SCOPED_PERMISSIONS,
  admin: Object.freeze([
    "organisation:read",
    "organisation:update",
    "downloads:read",
    "members:private:read",
    "members:invite",
    "members:remove",
    "members:role:update",
    "invitation:read",
    "licence:read",
    "licence:reveal",
    "device:read",
    "device:deactivate",
  ] as const satisfies readonly SecurityPermission[]),
  billing: Object.freeze([
    "organisation:read",
    "downloads:read",
    "billing:read",
    "billing:manage",
  ] as const satisfies readonly SecurityPermission[]),
  member: Object.freeze([
    "organisation:read",
    "downloads:read",
    "licence:read",
    "licence:reveal",
    "device:read",
    "device:deactivate",
  ] as const satisfies readonly SecurityPermission[]),
} satisfies Readonly<Record<OrganisationRole, readonly SecurityPermission[]>>);

export const PERSONAL_ACCOUNT_PERMISSIONS = Object.freeze([
  "organisation:create",
  "invitation:read",
  "invitation:accept",
  "downloads:read",
  "billing:read",
  "billing:manage",
  "licence:read",
  "licence:reveal",
  "licence:rotate",
  "device:read",
  "device:deactivate",
] as const satisfies readonly SecurityPermission[]);

export interface AuthorizationPrincipal {
  readonly kind: "browser_session" | "native_oauth";
  readonly subjectId: string;
  readonly sessionId: string;
  /** Active, freshly loaded membership for an organisation-scoped operation. */
  readonly organisationId?: string;
  readonly role?: OrganisationRole;
  /** Present only for a native OAuth principal. */
  readonly scopes?: readonly NativeOAuthScope[];
}

export interface ObjectAuthorizationContext {
  /** Absent only for a personal-account-owned object. */
  readonly organisationId?: string;
  /** Required for member device operations. */
  readonly ownerSubjectId?: string;
  /** Required for member licence operations. */
  readonly assignedSubjectId?: string;
  /** Server-resolved recipient account for personal invitation read/accept. */
  readonly invitedSubjectId?: string;
  /** Server-derived entitlement/release policy; mandatory for downloads. */
  readonly entitlementAllowsDownload?: boolean;
}

export type AuthorizationDenialReason =
  | "authentication_required"
  | "invalid_principal"
  | "permission_denied"
  | "scope_denied"
  | "organisation_mismatch"
  | "object_relationship_denied"
  | "member_management_denied"
  | "role_assignment_denied";

export type AuthorizationDecision =
  | Readonly<{ allowed: true; principal: AuthorizationPrincipal }>
  | Readonly<{ allowed: false; reason: AuthorizationDenialReason }>;

const ROLE_SET: ReadonlySet<string> = new Set(ORGANISATION_ROLES);
const PERMISSION_SET: ReadonlySet<string> = new Set(SECURITY_PERMISSIONS);
const SCOPE_SET: ReadonlySet<string> = new Set(NATIVE_OAUTH_SCOPES);

function hasAsciiControlCharacters(value: string): boolean {
  for (const character of value) {
    const codePoint = character.codePointAt(0);
    if (codePoint !== undefined && (codePoint <= 0x1f || codePoint === 0x7f)) return true;
  }
  return false;
}

function isNonEmptyOpaqueId(value: unknown): value is string {
  return (
    typeof value === "string" &&
    value.length > 0 &&
    value.length <= 200 &&
    !hasAsciiControlCharacters(value)
  );
}

export function isOrganisationRole(value: unknown): value is OrganisationRole {
  return typeof value === "string" && ROLE_SET.has(value);
}

function isSecurityPermission(value: unknown): value is SecurityPermission {
  return typeof value === "string" && PERMISSION_SET.has(value);
}

export function isNativeOAuthScope(value: unknown): value is NativeOAuthScope {
  return typeof value === "string" && SCOPE_SET.has(value);
}

export function isAuthorizationPrincipal(value: unknown): value is AuthorizationPrincipal {
  if (typeof value !== "object" || value === null) return false;

  const candidate = value as Partial<AuthorizationPrincipal>;
  if (
    (candidate.kind !== "browser_session" && candidate.kind !== "native_oauth") ||
    !isNonEmptyOpaqueId(candidate.subjectId) ||
    !isNonEmptyOpaqueId(candidate.sessionId)
  ) {
    return false;
  }

  const hasOrganisation = candidate.organisationId !== undefined || candidate.role !== undefined;
  if (
    hasOrganisation &&
    (!isNonEmptyOpaqueId(candidate.organisationId) || !isOrganisationRole(candidate.role))
  ) {
    return false;
  }

  if (candidate.kind === "native_oauth") {
    return Array.isArray(candidate.scopes) && candidate.scopes.every(isNativeOAuthScope);
  }

  return candidate.scopes === undefined;
}

export function createAuthorizationPrincipal(
  input: AuthorizationPrincipal,
): AuthorizationPrincipal {
  if (!isAuthorizationPrincipal(input)) throw new Error("Authorization principal is malformed");
  return Object.freeze({
    kind: input.kind,
    subjectId: input.subjectId,
    sessionId: input.sessionId,
    ...(input.organisationId === undefined ? {} : { organisationId: input.organisationId }),
    ...(input.role === undefined ? {} : { role: input.role }),
    ...(input.scopes === undefined ? {} : { scopes: Object.freeze([...input.scopes]) }),
  });
}

export function permissionsForRole(role: unknown): readonly SecurityPermission[] {
  return isOrganisationRole(role) ? ROLE_PERMISSION_MATRIX[role] : Object.freeze([]);
}

export function authorizePermission(
  principal: AuthorizationPrincipal | null | undefined,
  permission: SecurityPermission,
): AuthorizationDecision {
  if (principal === null || principal === undefined)
    return Object.freeze({ allowed: false, reason: "authentication_required" });
  if (!isAuthorizationPrincipal(principal))
    return Object.freeze({ allowed: false, reason: "invalid_principal" });

  const allowed =
    isSecurityPermission(permission) &&
    (principal.role === undefined
      ? (PERSONAL_ACCOUNT_PERMISSIONS as readonly SecurityPermission[]).includes(permission)
      : (ROLE_PERMISSION_MATRIX[principal.role] as readonly SecurityPermission[]).includes(
          permission,
        ));
  return allowed
    ? Object.freeze({ allowed: true, principal })
    : Object.freeze({ allowed: false, reason: "permission_denied" });
}

export function authorizeNativeScope(
  principal: AuthorizationPrincipal | null | undefined,
  requiredScope: NativeOAuthScope,
): AuthorizationDecision {
  if (principal === null || principal === undefined)
    return Object.freeze({ allowed: false, reason: "authentication_required" });
  if (!isAuthorizationPrincipal(principal))
    return Object.freeze({ allowed: false, reason: "invalid_principal" });
  if (principal.kind !== "native_oauth" || !principal.scopes?.includes(requiredScope)) {
    return Object.freeze({ allowed: false, reason: "scope_denied" });
  }

  return Object.freeze({ allowed: true, principal });
}

/**
 * Applies permission, tenant and member-to-object checks in that order.
 * Missing and cross-tenant objects deliberately produce internal-only reasons;
 * callers must map both to the same public resource_unavailable problem.
 */
export function authorizeObject(
  principal: AuthorizationPrincipal | null | undefined,
  permission: SecurityPermission,
  object: ObjectAuthorizationContext,
): AuthorizationDecision {
  const permissionDecision = authorizePermission(principal, permission);
  if (!permissionDecision.allowed) return permissionDecision;

  if (object.organisationId === undefined) {
    if (permissionDecision.principal.organisationId !== undefined) {
      return Object.freeze({ allowed: false, reason: "organisation_mismatch" });
    }
    if (permission === "downloads:read" && object.entitlementAllowsDownload !== true) {
      return Object.freeze({
        allowed: false,
        reason: "object_relationship_denied",
      });
    }
    const actorId = permissionDecision.principal.subjectId;
    const ownsPersonalObject =
      ((permission === "invitation:read" || permission === "invitation:accept") &&
        object.invitedSubjectId === actorId) ||
      ((permission === "downloads:read" ||
        permission === "licence:read" ||
        permission === "licence:reveal") &&
        object.assignedSubjectId === actorId) ||
      ((permission === "licence:rotate" ||
        permission === "device:read" ||
        permission === "device:deactivate" ||
        permission.startsWith("billing:")) &&
        object.ownerSubjectId === actorId);
    return ownsPersonalObject
      ? permissionDecision
      : Object.freeze({ allowed: false, reason: "object_relationship_denied" });
  }

  if (
    !isNonEmptyOpaqueId(object.organisationId) ||
    permissionDecision.principal.organisationId !== object.organisationId
  ) {
    return Object.freeze({ allowed: false, reason: "organisation_mismatch" });
  }
  if (permission === "downloads:read" && object.entitlementAllowsDownload !== true) {
    return Object.freeze({
      allowed: false,
      reason: "object_relationship_denied",
    });
  }

  if (permissionDecision.principal.role !== "member") return permissionDecision;

  if (
    permission === "downloads:read" &&
    object.assignedSubjectId !== permissionDecision.principal.subjectId
  ) {
    return Object.freeze({
      allowed: false,
      reason: "object_relationship_denied",
    });
  }

  if (
    (permission === "licence:read" || permission === "licence:reveal") &&
    object.assignedSubjectId !== permissionDecision.principal.subjectId
  ) {
    return Object.freeze({
      allowed: false,
      reason: "object_relationship_denied",
    });
  }

  if (
    (permission === "device:read" || permission === "device:deactivate") &&
    object.ownerSubjectId !== permissionDecision.principal.subjectId
  ) {
    return Object.freeze({
      allowed: false,
      reason: "object_relationship_denied",
    });
  }

  return permissionDecision;
}

export interface RoleAssignmentContext {
  readonly organisationId: string;
  readonly targetRole: OrganisationRole;
  readonly nextRole: OrganisationRole;
  readonly targetSubjectId: string;
}

export interface MemberInvitationContext {
  readonly organisationId: string;
  readonly invitedRole: OrganisationRole;
}

export function authorizeMemberInvitation(
  principal: AuthorizationPrincipal | null | undefined,
  context: MemberInvitationContext,
): AuthorizationDecision {
  const permissionDecision = authorizePermission(principal, "members:invite");
  if (!permissionDecision.allowed) return permissionDecision;
  if (
    !isNonEmptyOpaqueId(context.organisationId) ||
    permissionDecision.principal.organisationId !== context.organisationId
  ) {
    return Object.freeze({ allowed: false, reason: "organisation_mismatch" });
  }
  if (!isOrganisationRole(context.invitedRole) || context.invitedRole === "owner") {
    return Object.freeze({
      allowed: false,
      reason: "member_management_denied",
    });
  }
  return permissionDecision;
}

export interface MemberRemovalContext {
  readonly organisationId: string;
  readonly targetRole: OrganisationRole;
  readonly targetSubjectId: string;
}

export function authorizeMemberRemoval(
  principal: AuthorizationPrincipal | null | undefined,
  context: MemberRemovalContext,
): AuthorizationDecision {
  const permissionDecision = authorizePermission(principal, "members:remove");
  if (!permissionDecision.allowed) return permissionDecision;
  if (
    !isNonEmptyOpaqueId(context.organisationId) ||
    permissionDecision.principal.organisationId !== context.organisationId
  ) {
    return Object.freeze({ allowed: false, reason: "organisation_mismatch" });
  }
  if (
    !isOrganisationRole(context.targetRole) ||
    context.targetRole === "owner" ||
    !isNonEmptyOpaqueId(context.targetSubjectId) ||
    permissionDecision.principal.subjectId === context.targetSubjectId
  ) {
    return Object.freeze({
      allowed: false,
      reason: "member_management_denied",
    });
  }
  return permissionDecision;
}

export function authorizeRoleAssignment(
  principal: AuthorizationPrincipal | null | undefined,
  context: RoleAssignmentContext,
): AuthorizationDecision {
  const permissionDecision = authorizePermission(principal, "members:role:update");
  if (!permissionDecision.allowed) return permissionDecision;

  const actor = permissionDecision.principal;
  if (
    !isNonEmptyOpaqueId(context.organisationId) ||
    actor.organisationId !== context.organisationId
  ) {
    return Object.freeze({ allowed: false, reason: "organisation_mismatch" });
  }
  if (
    !isOrganisationRole(context.targetRole) ||
    !isOrganisationRole(context.nextRole) ||
    !isNonEmptyOpaqueId(context.targetSubjectId) ||
    actor.subjectId === context.targetSubjectId
  ) {
    return Object.freeze({ allowed: false, reason: "role_assignment_denied" });
  }
  if (context.targetRole === "owner" || context.nextRole === "owner") {
    return Object.freeze({ allowed: false, reason: "role_assignment_denied" });
  }

  if (actor.role === "owner") return permissionDecision;
  if (actor.role === "admin") return permissionDecision;

  return Object.freeze({ allowed: false, reason: "role_assignment_denied" });
}

export class AuthorizationPolicyError extends Error {
  override readonly name = "AuthorizationPolicyError";
  readonly reason: AuthorizationDenialReason;

  constructor(reason: AuthorizationDenialReason) {
    super("Security policy denied the operation");
    this.reason = reason;
  }
}

export function requireAuthorization(decision: AuthorizationDecision): AuthorizationPrincipal {
  if (!decision.allowed) throw new AuthorizationPolicyError(decision.reason);
  return decision.principal;
}
