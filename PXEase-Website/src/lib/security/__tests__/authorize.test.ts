import assert from "node:assert/strict";
import nodeTest from "node:test";

import {
  NATIVE_OAUTH_SCOPES,
  ORGANISATION_ROLES,
  ROLE_PERMISSION_MATRIX,
  SECURITY_PERMISSIONS,
  AuthorizationPolicyError,
  authorizeMemberInvitation,
  authorizeMemberRemoval,
  authorizeNativeScope,
  authorizeObject,
  authorizePermission,
  authorizeRoleAssignment,
  createAuthorizationPrincipal,
  isAuthorizationPrincipal,
  permissionsForRole,
  requireAuthorization,
  type AuthorizationPrincipal,
  type OrganisationRole,
  type SecurityPermission,
} from "../authorize.js";
import { evaluateStepUp, requireStepUp } from "../fresh-auth.js";

function test(name: string, body: () => void | Promise<void>): void {
  void nodeTest(name, body);
}

function principal(
  role: OrganisationRole,
  overrides: Partial<AuthorizationPrincipal> = {},
): AuthorizationPrincipal {
  return Object.freeze({
    kind: "browser_session",
    subjectId: "user_actor",
    sessionId: "session_current",
    organisationId: "org_current",
    role,
    ...overrides,
  });
}

test("role/permission matrix is exhaustive and deny-by-default", () => {
  for (const role of ORGANISATION_ROLES) {
    for (const permission of SECURITY_PERMISSIONS) {
      const expected = (ROLE_PERMISSION_MATRIX[role] as readonly SecurityPermission[]).includes(
        permission,
      );
      assert.equal(
        authorizePermission(principal(role), permission).allowed,
        expected,
        `${role} / ${permission}`,
      );
    }
  }

  for (let index = 0; index < 500; index += 1) {
    assert.deepEqual(permissionsForRole(`unknown-role-${index}`), []);
  }
  assert.equal(authorizePermission(null, "organisation:read").allowed, false);
});

test("object authorisation denies cross-organisation access for every role", () => {
  for (const role of ORGANISATION_ROLES) {
    const decision = authorizeObject(principal(role), "downloads:read", {
      organisationId: "org_other",
    });
    assert.deepEqual(decision, {
      allowed: false,
      reason: "organisation_mismatch",
    });
  }
});

test("members are bounded to assigned licences and their own devices", () => {
  const member = principal("member");
  assert.equal(
    authorizeObject(member, "licence:reveal", {
      organisationId: "org_current",
      assignedSubjectId: "user_actor",
    }).allowed,
    true,
  );
  assert.deepEqual(
    authorizeObject(member, "licence:reveal", {
      organisationId: "org_current",
      assignedSubjectId: "user_other",
    }),
    { allowed: false, reason: "object_relationship_denied" },
  );
  assert.equal(
    authorizeObject(member, "device:deactivate", {
      organisationId: "org_current",
      ownerSubjectId: "user_actor",
    }).allowed,
    true,
  );
  assert.equal(
    authorizeObject(member, "device:deactivate", {
      organisationId: "org_current",
      ownerSubjectId: "user_other",
    }).allowed,
    false,
  );
  assert.equal(
    authorizeObject(member, "downloads:read", {
      organisationId: "org_current",
      assignedSubjectId: "user_actor",
      entitlementAllowsDownload: true,
    }).allowed,
    true,
  );
  assert.equal(
    authorizeObject(member, "downloads:read", {
      organisationId: "org_current",
      assignedSubjectId: "user_other",
      entitlementAllowsDownload: true,
    }).allowed,
    false,
  );
  assert.equal(
    authorizeObject(member, "downloads:read", {
      organisationId: "org_current",
      assignedSubjectId: "user_actor",
      entitlementAllowsDownload: false,
    }).allowed,
    false,
  );
});

test("admin role changes can never target or create an owner", () => {
  const admin = principal("admin");
  assert.equal(
    authorizeRoleAssignment(admin, {
      organisationId: "org_current",
      targetRole: "member",
      nextRole: "billing",
      targetSubjectId: "user_other",
    }).allowed,
    true,
  );
  assert.equal(
    authorizeRoleAssignment(admin, {
      organisationId: "org_current",
      targetRole: "owner",
      nextRole: "admin",
      targetSubjectId: "user_other",
    }).allowed,
    false,
  );
  assert.equal(
    authorizeRoleAssignment(admin, {
      organisationId: "org_current",
      targetRole: "member",
      nextRole: "owner",
      targetSubjectId: "user_other",
    }).allowed,
    false,
  );
  assert.equal(
    authorizeRoleAssignment(principal("owner"), {
      organisationId: "org_current",
      targetRole: "member",
      nextRole: "owner",
      targetSubjectId: "user_other",
    }).allowed,
    false,
  );
  assert.equal(
    authorizeRoleAssignment(principal("owner"), {
      organisationId: "org_current",
      targetRole: "owner",
      nextRole: "admin",
      targetSubjectId: "user_other",
    }).allowed,
    false,
  );
});

test("member invitations and removals cannot create, remove or impersonate an owner transition", () => {
  const admin = principal("admin");
  assert.equal(
    authorizeMemberInvitation(admin, {
      organisationId: "org_current",
      invitedRole: "member",
    }).allowed,
    true,
  );
  assert.deepEqual(
    authorizeMemberInvitation(admin, {
      organisationId: "org_current",
      invitedRole: "owner",
    }),
    {
      allowed: false,
      reason: "member_management_denied",
    },
  );
  assert.equal(
    authorizeMemberRemoval(admin, {
      organisationId: "org_current",
      targetRole: "member",
      targetSubjectId: "user_other",
    }).allowed,
    true,
  );
  assert.equal(
    authorizeMemberRemoval(admin, {
      organisationId: "org_current",
      targetRole: "owner",
      targetSubjectId: "user_owner",
    }).allowed,
    false,
  );
  assert.equal(
    authorizeMemberRemoval(admin, {
      organisationId: "org_current",
      targetRole: "member",
      targetSubjectId: "user_actor",
    }).allowed,
    false,
  );
  assert.equal(
    authorizeMemberInvitation(admin, {
      organisationId: "org_other",
      invitedRole: "member",
    }).allowed,
    false,
  );
  assert.equal(
    authorizeMemberRemoval(admin, {
      organisationId: "org_other",
      targetRole: "member",
      targetSubjectId: "user_other",
    }).allowed,
    false,
  );
});

test("malformed runtime principal shapes fail closed without throwing", () => {
  assert.equal(
    isAuthorizationPrincipal({
      kind: "browser_session",
      subjectId: "user_actor",
      sessionId: "session_current",
      organisationId: "org_current",
      role: "member",
      scopes: "account:read",
    }),
    false,
  );
  assert.equal(
    isAuthorizationPrincipal({
      kind: "browser_session",
      subjectId: "user_actor",
      sessionId: "session_current",
      scopes: ["account:read"],
    }),
    false,
  );
  assert.equal(
    isAuthorizationPrincipal({
      kind: "browser_session",
      subjectId: "user_actor",
      sessionId: "session_current",
      organisationId: "org_current",
    }),
    false,
  );
  const malformedTarget = {
    organisationId: "org_current",
    targetRole: "member" as const,
    nextRole: "member" as const,
    targetSubjectId: "user_other",
  };
  Object.defineProperty(malformedTarget, "targetRole", { value: "unexpected" });
  assert.equal(authorizeRoleAssignment(principal("admin"), malformedTarget).allowed, false);
});

test("personal principals have bounded permissions and require explicit object ownership", () => {
  const personal = createAuthorizationPrincipal({
    kind: "browser_session",
    subjectId: "user_personal",
    sessionId: "session_personal",
  });
  assert.equal(Object.isFrozen(personal), true);
  assert.equal(authorizePermission(personal, "organisation:create").allowed, true);
  assert.equal(authorizePermission(principal("owner"), "organisation:create").allowed, false);
  assert.equal(
    authorizeObject(personal, "invitation:read", {
      invitedSubjectId: "user_personal",
    }).allowed,
    true,
  );
  assert.equal(
    authorizeObject(personal, "invitation:accept", {
      invitedSubjectId: "user_other",
    }).allowed,
    false,
  );
  assert.equal(authorizePermission(principal("owner"), "invitation:accept").allowed, false);
  assert.equal(authorizePermission(personal, "licence:rotate").allowed, true);
  assert.equal(authorizePermission(personal, "members:invite").allowed, false);
  assert.equal(
    authorizeObject(personal, "downloads:read", {
      assignedSubjectId: "user_personal",
      entitlementAllowsDownload: true,
    }).allowed,
    true,
  );
  assert.equal(
    authorizeObject(personal, "downloads:read", {
      assignedSubjectId: "user_other",
      entitlementAllowsDownload: true,
    }).allowed,
    false,
  );
  assert.equal(
    authorizeObject(personal, "licence:rotate", {
      ownerSubjectId: "user_personal",
    }).allowed,
    true,
  );
  assert.equal(
    authorizeObject(personal, "licence:rotate", {
      ownerSubjectId: "user_other",
    }).allowed,
    false,
  );
});

test("organisation metadata permissions map to tenant and member relationships", () => {
  const admin = principal("admin");
  assert.equal(authorizePermission(admin, "organisation:update").allowed, true);
  assert.equal(authorizePermission(admin, "members:private:read").allowed, true);
  assert.equal(authorizePermission(admin, "invitation:read").allowed, true);
  assert.equal(authorizePermission(principal("billing"), "members:private:read").allowed, false);

  const member = principal("member");
  assert.equal(
    authorizeObject(member, "licence:read", {
      organisationId: "org_current",
      assignedSubjectId: "user_actor",
    }).allowed,
    true,
  );
  assert.equal(
    authorizeObject(member, "licence:read", {
      organisationId: "org_current",
      assignedSubjectId: "user_other",
    }).allowed,
    false,
  );
  assert.equal(
    authorizeObject(member, "device:read", {
      organisationId: "org_current",
      ownerSubjectId: "user_actor",
    }).allowed,
    true,
  );
  assert.equal(
    authorizeObject(member, "device:read", {
      organisationId: "org_current",
      ownerSubjectId: "user_other",
    }).allowed,
    false,
  );
});

test("native principals require an explicit scope as well as domain authorisation", () => {
  const native = principal("member", {
    kind: "native_oauth",
    scopes: ["account:read", "licence:read"],
  });
  assert.equal(authorizeNativeScope(native, "licence:read").allowed, true);
  assert.deepEqual(authorizeNativeScope(native, "device:manage"), {
    allowed: false,
    reason: "scope_denied",
  });
  assert.equal(NATIVE_OAUTH_SCOPES.length, 5);
});

test("direct action invocation cannot bypass object authorisation or step-up", async () => {
  const now = Date.UTC(2026, 7, 29, 12, 0, 0);
  async function revealAction(
    actor: AuthorizationPrincipal | null,
    assignedSubjectId: string,
    authenticatedAt: number,
    mfaAuthenticatedAt?: number,
  ): Promise<string> {
    const verified = requireAuthorization(
      authorizeObject(actor, "licence:reveal", {
        organisationId: "org_current",
        assignedSubjectId,
      }),
    );
    requireStepUp(
      evaluateStepUp(
        "licence.reveal",
        {
          primaryAuthenticatedAt: authenticatedAt,
          ...(mfaAuthenticatedAt === undefined ? {} : { mfaAuthenticatedAt }),
          mfaEnrolled: true,
          risk: "normal",
        },
        now,
      ),
    );
    return verified.subjectId;
  }

  await assert.rejects(() => revealAction(null, "user_actor", now, now), AuthorizationPolicyError);
  await assert.rejects(
    () => revealAction(principal("member"), "user_other", now, now),
    AuthorizationPolicyError,
  );
  await assert.rejects(() => revealAction(principal("member"), "user_actor", now - 901_000, now));
  await assert.rejects(() => revealAction(principal("member"), "user_actor", now, undefined));
  assert.equal(await revealAction(principal("member"), "user_actor", now, now), "user_actor");
});
