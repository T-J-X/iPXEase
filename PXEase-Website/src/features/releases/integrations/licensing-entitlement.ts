import "server-only";

import { getDownloadEntitlement } from "@/features/licensing/public/get-download-entitlement";
import type { PrincipalDownloadEntitlement } from "@/features/licensing/public/licensing-dtos";

import type { DownloadEntitlementDecision } from "../application/account-download-service";

const SAFE_CODE = /^[a-z][a-z0-9._-]{0,95}$/u;
const SAFE_ID = /^[A-Za-z0-9][A-Za-z0-9._:-]{0,199}$/u;

function isValidDate(value: string): boolean {
  return Number.isFinite(Date.parse(value));
}

function isReleaseChannel(value: string): value is "stable" | "beta" {
  return value === "stable" || value === "beta";
}

function isMacArchitecture(value: string): value is "arm64" | "x86_64" {
  return value === "arm64" || value === "x86_64";
}

function mapIneligibleReason(
  reason: PrincipalDownloadEntitlement["reason"],
): Extract<DownloadEntitlementDecision, { state: "ineligible" }>["reason"] {
  if (reason === "expired") return "expired";
  if (reason === "revoked") return "revoked";
  return "no-entitlement";
}

function mapEligible(
  entitlement: PrincipalDownloadEntitlement,
): DownloadEntitlementDecision {
  const compatibility = entitlement.compatibility;
  const productCodes = compatibility.productCodes;
  const channels = compatibility.releaseChannels;
  const architectures = compatibility.architectures;
  const freshness = entitlement.freshness;
  const validOwner =
    entitlement.ownerRelationship.owner === "user"
      ? entitlement.ownerRelationship.relationship === "self"
      : entitlement.ownerRelationship.relationship === "verified_member" &&
        entitlement.ownerRelationship.membershipRequired === true &&
        SAFE_ID.test(entitlement.ownerRelationship.organisationId);

  if (
    entitlement.decision !== "eligible" ||
    entitlement.canDownload !== true ||
    !SAFE_ID.test(entitlement.licenceId) ||
    (entitlement.state !== "active" &&
      entitlement.state !== "past_due_grace" &&
      entitlement.state !== "cancel_scheduled") ||
    productCodes.length < 1 ||
    !productCodes.every((value) => SAFE_CODE.test(value)) ||
    new Set(productCodes).size !== productCodes.length ||
    channels.length < 1 ||
    !channels.every(isReleaseChannel) ||
    new Set(channels).size !== channels.length ||
    architectures.length < 1 ||
    !architectures.every(isMacArchitecture) ||
    new Set(architectures).size !== architectures.length ||
    (compatibility.maximumMajorVersion !== null &&
      (!Number.isSafeInteger(compatibility.maximumMajorVersion) ||
        compatibility.maximumMajorVersion < 0)) ||
    (compatibility.updateCoverageEndsAt !== null &&
      !isValidDate(compatibility.updateCoverageEndsAt)) ||
    freshness.status !== "fresh" ||
    freshness.source === "provisioning_projection" ||
    !isValidDate(freshness.observedAt) ||
    !isValidDate(freshness.staleAfter) ||
    Date.parse(freshness.observedAt) > Date.parse(freshness.staleAfter) ||
    Date.parse(freshness.observedAt) > Date.now() ||
    Date.now() >= Date.parse(freshness.staleAfter) ||
    entitlement.reason !== "active" ||
    !validOwner
  ) {
    return Object.freeze({ state: "degraded" });
  }

  return Object.freeze({
    state: "eligible",
    entitlementState: entitlement.state,
    productCodes: Object.freeze([...productCodes]),
    channels: Object.freeze(channels.filter(isReleaseChannel)),
    architectures: Object.freeze(architectures.filter(isMacArchitecture)),
    maximumMajorVersion: compatibility.maximumMajorVersion,
    updateCoverageEndsAt: compatibility.updateCoverageEndsAt,
    ownerRelationship:
      entitlement.ownerRelationship.owner === "user"
        ? Object.freeze({ owner: "user", relationship: "self" })
        : Object.freeze({
            owner: "organisation",
            relationship: "verified_member",
            organisationId: entitlement.ownerRelationship.organisationId,
            membershipRequired: true,
          }),
    freshness: Object.freeze({
      source: freshness.source,
      status: freshness.status,
      observedAt: freshness.observedAt,
      staleAfter: freshness.staleAfter,
    }),
  });
}

/** Canonical W17 adapter. It invokes the no-argument principal-scoped query on every call. */
export async function getCurrentDownloadEntitlementDecision(): Promise<DownloadEntitlementDecision> {
  const result = await getDownloadEntitlement();
  if (result.state !== "success") {
    return Object.freeze({
      state: "degraded",
      ...(result.problem.retryAfterSeconds === undefined
        ? {}
        : { retryAfterSeconds: result.problem.retryAfterSeconds }),
    });
  }
  const entitlement = result.data.entitlement;
  if (entitlement.decision === "eligible") return mapEligible(entitlement);
  if (entitlement.decision === "degraded")
    return Object.freeze({ state: "degraded" });
  return Object.freeze({
    state: "ineligible",
    reason:
      entitlement.decision === "revoked"
        ? "revoked"
        : mapIneligibleReason(entitlement.reason),
  });
}
