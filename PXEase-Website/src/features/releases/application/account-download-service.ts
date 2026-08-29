import "server-only";

import {
  issueDownloadGrant,
  type DownloadGrantPrincipalScope,
  type DownloadGrantRepository,
  type IssuedDownloadGrant,
} from "../authorization/download-grants";
import {
  selectCurrentCompatibleRelease,
  selectCurrentPublicRelease,
  type ReleaseCatalogueSnapshot,
} from "../domain/release-selection";
import type {
  DownloadEligibleEntitlementState,
  MacArchitecture,
  ReleaseManifest,
} from "../domain/release-manifest";
import {
  toAccountReleaseMetadata,
  type AccountDownloadDTO,
  type CurrentAccountDownloadInput,
  type IssueAccountDownloadResult,
} from "../public/account-downloads";

export type DownloadEntitlementDecision =
  | Readonly<{
      state: "eligible";
      entitlementState: DownloadEligibleEntitlementState;
      productCodes: readonly string[];
      channels: readonly ("stable" | "beta")[];
      architectures?: readonly MacArchitecture[];
      maximumMajorVersion: number | null;
      updateCoverageEndsAt: string | null;
      ownerRelationship:
        | Readonly<{ owner: "user"; relationship: "self" }>
        | Readonly<{
            owner: "organisation";
            relationship: "verified_member";
            organisationId: string;
            membershipRequired: true;
          }>;
      freshness: Readonly<{
        source: "keygen_reconciled_projection" | "bounded_signed_lease";
        status: "fresh";
        observedAt: string;
        staleAfter: string;
      }>;
    }>
  | Readonly<{
      state: "ineligible";
      reason: "no-entitlement" | "expired" | "revoked";
    }>
  | Readonly<{ state: "degraded"; retryAfterSeconds?: number }>;

export interface AccountDownloadServiceDependencies<Principal> {
  /** Calls W17's no-argument principal query independently on every operation. */
  getEntitlementForCurrentPrincipal(): Promise<DownloadEntitlementDecision>;
  getReleaseCatalogue(): Promise<ReleaseCatalogueSnapshot>;
  /** Production supplies the exact W07 permission and object/BOLA adapter. */
  authorizePrincipalForEntitlement(
    principal: Principal,
    entitlement: Extract<DownloadEntitlementDecision, { state: "eligible" }>,
  ): DownloadGrantPrincipalScope | null;
  readonly grantRepository: DownloadGrantRepository;
  now(): Date;
}

export interface IssuedAccountDownload {
  readonly result: IssueAccountDownloadResult;
  /** Server boundary consumes this value as an HttpOnly cookie; never serialize it. */
  readonly grant?: IssuedDownloadGrant;
}

function noCompatible(
  current: ReleaseManifest | null,
): Extract<AccountDownloadDTO, { state: "no-compatible" }> {
  return Object.freeze({
    state: "no-compatible",
    currentRelease: current === null ? null : toAccountReleaseMetadata(current),
    canRequestDownload: false,
  });
}

export function entitlementAllowsRelease(
  entitlement: Extract<DownloadEntitlementDecision, { state: "eligible" }>,
  release: ReleaseManifest,
): boolean {
  if (
    !release.eligibility.productKeys.some((productKey) =>
      entitlement.productCodes.includes(productKey),
    )
  )
    return false;
  if (
    !release.eligibility.entitlementStates.includes(
      entitlement.entitlementState,
    )
  )
    return false;
  if (!entitlement.channels.includes(release.channel)) return false;
  const entitledArchitectures = entitlement.architectures;
  if (
    entitledArchitectures !== undefined &&
    !release.artifact.architectures.some((architecture) =>
      entitledArchitectures.includes(architecture),
    )
  ) {
    return false;
  }
  const releaseMajor = Number(release.version.split(".")[0]);
  if (
    !Number.isSafeInteger(releaseMajor) ||
    (entitlement.maximumMajorVersion !== null &&
      releaseMajor > entitlement.maximumMajorVersion)
  ) {
    return false;
  }
  if (
    entitlement.updateCoverageEndsAt !== null &&
    (release.publishedAt === undefined ||
      !Number.isFinite(Date.parse(entitlement.updateCoverageEndsAt)) ||
      Date.parse(release.publishedAt) >
        Date.parse(entitlement.updateCoverageEndsAt))
  ) {
    return false;
  }
  return true;
}

type AvailableAccountDownloadDTO = Extract<
  AccountDownloadDTO,
  { state: "available" }
>;

type ResolvedAccountDownload =
  | Readonly<{
      dto: AvailableAccountDownloadDTO;
      manifest: ReleaseManifest;
      principalScope: DownloadGrantPrincipalScope;
    }>
  | Readonly<{ dto: Exclude<AccountDownloadDTO, AvailableAccountDownloadDTO> }>;

async function resolveAccountDownload<Principal>(
  principal: Principal,
  input: CurrentAccountDownloadInput,
  dependencies: AccountDownloadServiceDependencies<Principal>,
): Promise<ResolvedAccountDownload> {
  let catalogue: ReleaseCatalogueSnapshot;
  let entitlement: DownloadEntitlementDecision;
  try {
    [catalogue, entitlement] = await Promise.all([
      dependencies.getReleaseCatalogue(),
      dependencies.getEntitlementForCurrentPrincipal(),
    ]);
  } catch {
    return Object.freeze({
      dto: Object.freeze({ state: "degraded", canRequestDownload: false }),
    });
  }

  if (entitlement.state === "degraded") {
    return Object.freeze({
      dto: Object.freeze({
        state: "degraded",
        ...(entitlement.retryAfterSeconds === undefined
          ? {}
          : { retryAfterSeconds: entitlement.retryAfterSeconds }),
        canRequestDownload: false,
      }),
    });
  }
  if (entitlement.state === "ineligible") {
    return Object.freeze({
      dto: Object.freeze({
        state: "ineligible",
        reason: entitlement.reason,
        canRequestDownload: false,
      }),
    });
  }

  // ASVS 8.2.2: both tenant and assigned subject are server-derived here.
  const principalScope = dependencies.authorizePrincipalForEntitlement(
    principal,
    entitlement,
  );
  if (principalScope === null) {
    return Object.freeze({
      dto: Object.freeze({
        state: "ineligible",
        reason: "access-denied",
        canRequestDownload: false,
      }),
    });
  }

  const current = selectCurrentPublicRelease(catalogue);
  if (current.state === "prelaunch")
    return Object.freeze({ dto: noCompatible(null) });
  if (current.state === "degraded") {
    return Object.freeze({
      dto: Object.freeze({ state: "degraded", canRequestDownload: false }),
    });
  }
  if (current.manifest.state === "paused") {
    if (current.manifest.pause === undefined) {
      return Object.freeze({
        dto: Object.freeze({ state: "degraded", canRequestDownload: false }),
      });
    }
    return Object.freeze({
      dto: Object.freeze({
        state: "paused",
        release: toAccountReleaseMetadata(current.manifest),
        noticeId: current.manifest.pause.noticeId,
        canRequestDownload: false,
      }),
    });
  }
  if (current.manifest.state === "recalled") {
    if (current.manifest.recall === undefined) {
      return Object.freeze({
        dto: Object.freeze({ state: "degraded", canRequestDownload: false }),
      });
    }
    return Object.freeze({
      dto: Object.freeze({
        state: "recalled",
        release: toAccountReleaseMetadata(current.manifest),
        noticeId: current.manifest.recall.noticeId,
        canRequestDownload: false,
      }),
    });
  }

  let selected = current.manifest;
  if (input.target !== undefined) {
    const compatibility = selectCurrentCompatibleRelease(
      catalogue,
      input.target,
    );
    if (compatibility.state === "degraded") {
      return Object.freeze({
        dto: Object.freeze({ state: "degraded", canRequestDownload: false }),
      });
    }
    if (compatibility.state !== "available") {
      return Object.freeze({ dto: noCompatible(current.manifest) });
    }
    selected = compatibility.manifest;
  }
  if (!entitlementAllowsRelease(entitlement, selected)) {
    return Object.freeze({ dto: noCompatible(current.manifest) });
  }

  return Object.freeze({
    dto: Object.freeze({
      state: "available",
      release: toAccountReleaseMetadata(selected),
      canRequestDownload: true,
    }),
    manifest: selected,
    principalScope,
  });
}

export async function queryAccountDownload<Principal>(
  principal: Principal,
  input: CurrentAccountDownloadInput,
  dependencies: AccountDownloadServiceDependencies<Principal>,
): Promise<AccountDownloadDTO> {
  return (await resolveAccountDownload(principal, input, dependencies)).dto;
}

export async function issueAccountDownloadGrant<Principal>(
  principal: Principal,
  input: CurrentAccountDownloadInput & Readonly<{ releaseId: string }>,
  dependencies: AccountDownloadServiceDependencies<Principal>,
): Promise<IssuedAccountDownload> {
  const resolved = await resolveAccountDownload(principal, input, dependencies);
  if (
    !("manifest" in resolved) ||
    resolved.dto.release.releaseId !== input.releaseId
  ) {
    return Object.freeze({
      result:
        resolved.dto.state === "available"
          ? Object.freeze({
              state: "ineligible",
              reason: "access-denied",
              canRequestDownload: false,
            })
          : resolved.dto,
    });
  }

  const grant = await issueDownloadGrant(
    dependencies.grantRepository,
    resolved.principalScope,
    resolved.manifest,
    { now: dependencies.now() },
  );
  return Object.freeze({
    result: Object.freeze({
      state: "issued",
      release: resolved.dto.release,
      href: grant.href,
      expiresAt: grant.expiresAt,
    }),
    grant,
  });
}
