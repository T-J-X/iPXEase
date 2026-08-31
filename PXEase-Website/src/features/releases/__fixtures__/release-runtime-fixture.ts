// cspell:words pseudonymize

import type { CurrentReleaseCatalogueDto, ReleaseManifestDto } from "@/contracts/releases";
import type {
  CurrentReleaseCatalogueRepository,
  DownloadGrantRepository as CanonicalDownloadGrantRepository,
  ReleaseAuditTransaction,
  ReleaseRepository,
} from "@/contracts/gateways/release-repository";
import type { SecurityAuditContext, SecurityAuditSink } from "@/lib/security/audit";
import type { AtomicRateLimitStore } from "@/lib/security/rate-limit";

import {
  FakeDownloadGrantRepository,
  FakeReleaseArtifactAccess,
} from "./fake-release-infrastructure";
import type { DownloadGrantRepository } from "../authorization/download-grants";
import type { ReleaseCatalogueSnapshot } from "../domain/release-selection";
import type { CanonicalCurrentReleaseInput } from "../integrations/canonical-release-catalogue";
import type { ReleaseRuntime } from "../server/release-runtime";
import type { ReleaseArtifactAccess } from "../storage/release-artifact-access";

export interface FakeReleaseRuntimeControls {
  readonly auditEvents: SecurityAuditContext[];
  auditFails: boolean;
  rateAllowed: boolean;
  retryAfterSeconds: number;
}

export interface FakeReleaseRuntimeOptions {
  readonly allowHttpLocalhost?: boolean;
  readonly artifactAccess?: ReleaseArtifactAccess;
  readonly canonicalCatalogue?: CurrentReleaseCatalogueDto;
  readonly canonicalReleases?: ReadonlyMap<string, ReleaseManifestDto>;
  readonly catalogueSnapshot: ReleaseCatalogueSnapshot;
  readonly grantRepository?: DownloadGrantRepository;
  readonly now?: Date;
  readonly trustedOrigins?: readonly string[];
  adaptReleaseCatalogue?(input: CanonicalCurrentReleaseInput): Promise<ReleaseCatalogueSnapshot>;
  pseudonymizeRateLimitSubject?(kind: "network" | "principal" | "resource", value: string): string;
}

async function unavailableCanonicalMutation(): Promise<never> {
  throw new Error("Synthetic canonical mutation port is unavailable");
}

/** Test-only complete composition fixture; no producer or production fallback imports it. */
export function createFakeReleaseRuntime(
  controls: FakeReleaseRuntimeControls,
  options: FakeReleaseRuntimeOptions,
): ReleaseRuntime {
  const now = options.now ?? new Date("2026-08-29T11:00:00.000Z");
  const rateLimitStore: AtomicRateLimitStore = {
    consume: async (requests) =>
      requests.map((request) => ({
        key: request.key,
        allowed: controls.rateAllowed,
        remaining: controls.rateAllowed ? 4 : 0,
        retryAfterSeconds: controls.rateAllowed ? null : controls.retryAfterSeconds,
      })),
  };
  const releases: ReleaseRepository = Object.freeze({
    getById: async (releaseId: Parameters<ReleaseRepository["getById"]>[0]) =>
      options.canonicalReleases?.get(String(releaseId)),
    getByManifestDigest: async (digest: Parameters<ReleaseRepository["getByManifestDigest"]>[0]) =>
      [...(options.canonicalReleases?.values() ?? [])].find(
        (release) => release.manifestDigest === digest,
      ),
  });
  const catalogue: CurrentReleaseCatalogueRepository = Object.freeze({
    getCurrent: async () => options.canonicalCatalogue,
  });
  const transactions: ReleaseAuditTransaction = Object.freeze({
    commitCandidateWithAudit: unavailableCanonicalMutation,
    publishWithAudit: unavailableCanonicalMutation,
    transitionWithAudit: unavailableCanonicalMutation,
  });
  const downloadGrants: CanonicalDownloadGrantRepository = Object.freeze({
    createWithAudit: unavailableCanonicalMutation,
    reserveAccess: unavailableCanonicalMutation,
    revoke: unavailableCanonicalMutation,
  });
  const auditSink: SecurityAuditSink = Object.freeze({
    emit: async (event: SecurityAuditContext) => {
      if (controls.auditFails) throw new Error("Synthetic audit outage");
      controls.auditEvents.push(event);
    },
  });
  return Object.freeze({
    persistence: Object.freeze({
      releases,
      catalogue,
      transactions,
      downloadGrants,
    }),
    grantRepository: options.grantRepository ?? new FakeDownloadGrantRepository(),
    artifactAccess: options.artifactAccess ?? new FakeReleaseArtifactAccess(() => now),
    rateLimitStore,
    auditSink,
    trustedOrigins: Object.freeze([
      ...(options.trustedOrigins ?? ["https://account.ipxease.test"]),
    ]),
    ...(options.allowHttpLocalhost === undefined
      ? {}
      : { allowHttpLocalhost: options.allowHttpLocalhost }),
    adaptReleaseCatalogue: async (input: CanonicalCurrentReleaseInput) =>
      options.adaptReleaseCatalogue === undefined
        ? options.catalogueSnapshot
        : options.adaptReleaseCatalogue(input),
    pseudonymizeRateLimitSubject: (kind: "network" | "principal" | "resource", value: string) =>
      options.pseudonymizeRateLimitSubject === undefined
        ? `h1_${"a".repeat(24)}`
        : options.pseudonymizeRateLimitSubject(kind, value),
    readNetworkIdentifier: () => "198.51.100.10",
    generateAuditEventId: () => "audit-download-action-test",
    now: () => new Date(now),
  });
}
