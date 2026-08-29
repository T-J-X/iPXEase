import "server-only";

import type { OrganisationTransactionGateway } from "@/contracts/gateways/organisation-transaction";
import type { Database } from "@/db/client";
import {
  createOrganisationAtomicRateLimitStore,
  createOrganisationRateLimitSubjectResolver,
  createOrganisationSecurityAuditSink,
  type OrganisationRateLimitSubjectResolver,
} from "@/db/organisation-security";
import { organisationTransactionGateway } from "@/db/organisations";
import { env } from "@/env";
import type { SecurityAuditSink } from "@/lib/security/audit";
import type { AtomicRateLimitStore } from "@/lib/security/rate-limit";

import { getRuntimeDatabase } from "./database";

export interface OrganisationInfrastructure {
  readonly database: Database;
  readonly transactionGateway: OrganisationTransactionGateway;
  readonly securityAuditSink: SecurityAuditSink;
  readonly rateLimitStore: AtomicRateLimitStore;
  readonly rateLimitSubjectResolver: OrganisationRateLimitSubjectResolver;
}

let organisationInfrastructure: OrganisationInfrastructure | undefined;

function requireRateLimitHmacKey(): string {
  const key = env.IPXEASE_RATE_LIMIT_HMAC_KEY_V1;
  if (!key || Buffer.byteLength(key, "utf8") < 32) {
    throw new Error("Organisation security key configuration is unavailable");
  }

  return key;
}

/**
 * Shared server infrastructure only. Request/network facts remain per-request
 * inputs and are never captured in this process-level object.
 */
export function getOrganisationInfrastructure(): OrganisationInfrastructure {
  if (organisationInfrastructure) {
    return organisationInfrastructure;
  }

  const hmacKey = requireRateLimitHmacKey();
  const database = getRuntimeDatabase();
  organisationInfrastructure = Object.freeze({
    database,
    transactionGateway: organisationTransactionGateway(database),
    securityAuditSink: createOrganisationSecurityAuditSink(database),
    rateLimitStore: createOrganisationAtomicRateLimitStore(database),
    rateLimitSubjectResolver: createOrganisationRateLimitSubjectResolver(database, {
      hmacKey,
    }),
  });

  return organisationInfrastructure;
}
