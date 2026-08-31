import "server-only";

import {
  authorizeObject,
  authorizePermission,
  requireAuthorization,
  type AuthorizationPrincipal,
} from "@/lib/security/authorize";

import type { DownloadEntitlementDecision } from "../application/account-download-service";
import type { DownloadGrantPrincipalScope } from "../authorization/download-grants";

/** Exact W07 permission + object/BOLA adapter for a server-derived W17 entitlement. */
export function authorizePrincipalForDownloadEntitlement(
  principal: AuthorizationPrincipal,
  entitlement: Extract<DownloadEntitlementDecision, { state: "eligible" }>,
): DownloadGrantPrincipalScope | null {
  if (principal.kind !== "browser_session") return null;
  try {
    requireAuthorization(authorizePermission(principal, "downloads:read"));
    const organisationId =
      entitlement.ownerRelationship.owner === "organisation"
        ? entitlement.ownerRelationship.organisationId
        : undefined;
    requireAuthorization(
      authorizeObject(principal, "downloads:read", {
        ...(organisationId === undefined ? {} : { organisationId }),
        assignedSubjectId: principal.subjectId,
        entitlementAllowsDownload: true,
      }),
    );
    return Object.freeze({
      subjectId: principal.subjectId,
      sessionId: principal.sessionId,
      ...(organisationId === undefined ? {} : { organisationId }),
    });
  } catch {
    return null;
  }
}
