// cspell:words pseudonymize

import "server-only";

import type {
  CurrentReleaseCatalogueRepository,
  DownloadGrantRepository as CanonicalDownloadGrantRepository,
  ReleaseAuditTransaction,
  ReleaseRepository,
} from "@/contracts/gateways/release-repository";
import type { SecurityAuditSink } from "@/lib/security/audit";
import type { AtomicRateLimitStore } from "@/lib/security/rate-limit";

import type { DownloadGrantRepository } from "../authorization/download-grants";
import type { ReleaseCatalogueSnapshot } from "../domain/release-selection";
import type { CanonicalCurrentReleaseInput } from "../integrations/canonical-release-catalogue";
import type { ReleaseArtifactAccess } from "../storage/release-artifact-access";

/** Canonical W05 ports retained at the composition boundary, never redefined by W18. */
export interface CanonicalReleasePersistence {
  readonly releases: ReleaseRepository;
  readonly catalogue: CurrentReleaseCatalogueRepository;
  readonly transactions: ReleaseAuditTransaction;
  readonly downloadGrants: CanonicalDownloadGrantRepository;
}

export interface ReleaseRuntime {
  readonly persistence: CanonicalReleasePersistence;
  /** W18 adapter over W05 data, including bounded resumable grant replay. */
  readonly grantRepository: DownloadGrantRepository;
  readonly artifactAccess: ReleaseArtifactAccess;
  readonly rateLimitStore: AtomicRateLimitStore;
  readonly auditSink: SecurityAuditSink;
  readonly trustedOrigins: readonly string[];
  readonly allowHttpLocalhost?: boolean;
  /** Adapts the exact W05 read supplied by getVerifiedReleaseCatalogue. */
  adaptReleaseCatalogue(canonical: CanonicalCurrentReleaseInput): Promise<ReleaseCatalogueSnapshot>;
  /** Returns a versioned HMAC; callers still validate it with W07's opaque-subject factory. */
  pseudonymizeRateLimitSubject(kind: "network" | "principal" | "resource", value: string): string;
  readNetworkIdentifier(headers: Headers): string;
  generateAuditEventId(): string;
  now(): Date;
}

/**
 * Phase A intentionally has no process-global mutable registry or in-memory
 * production fallback. W00 will wire the W05/W07/W20 adapters on the integrated
 * baseline; until then every configured operation fails closed.
 */
async function loadIntegratedReleaseRuntime(): Promise<ReleaseRuntime | null> {
  return null;
}

export function getReleaseRuntime(): Promise<ReleaseRuntime | null> {
  return loadIntegratedReleaseRuntime();
}
