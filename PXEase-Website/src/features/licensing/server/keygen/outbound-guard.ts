import { enforceLicensingServerOnly } from "../only";
enforceLicensingServerOnly();

import { validateExternalUrl, validateResolvedExternalAddresses } from "@/lib/security/origin";

import { KEYGEN_API_ORIGIN } from "./config";

export class KeygenOutboundPolicyError extends Error {
  readonly code = "KEYGEN_OUTBOUND_POLICY_DENIED";

  constructor() {
    super("Keygen outbound request was denied by network policy");
    this.name = "KeygenOutboundPolicyError";
  }
}

export interface KeygenOutboundGuard {
  assertAllowed(url: URL, signal?: AbortSignal): Promise<void>;
}

/**
 * The resolver must perform a fresh lookup immediately before fetch. The
 * injected classifier is owned by the shared platform/network policy; W17 does
 * not maintain a second private/public address list.
 */
export function createKeygenOutboundGuard(
  dependencies: Readonly<{
    resolveAddresses(hostname: string, signal?: AbortSignal): Promise<readonly string[]>;
    isPublicAddress(address: string): boolean;
  }>,
): KeygenOutboundGuard {
  return Object.freeze({
    async assertAllowed(url: URL, signal?: AbortSignal): Promise<void> {
      if (signal?.aborted) throw new KeygenOutboundPolicyError();
      const lexical = validateExternalUrl(url.toString(), {
        allowedOrigins: [KEYGEN_API_ORIGIN],
        allowedPathPrefixes: ["/v1/accounts/"],
        maxLength: 2_048,
      });
      if (!lexical.allowed || lexical.redirects !== "manual") {
        throw new KeygenOutboundPolicyError();
      }

      let addresses: readonly string[];
      try {
        addresses = await dependencies.resolveAddresses(url.hostname, signal);
      } catch {
        throw new KeygenOutboundPolicyError();
      }
      if (
        signal?.aborted ||
        !validateResolvedExternalAddresses(addresses, dependencies.isPublicAddress)
      ) {
        throw new KeygenOutboundPolicyError();
      }
    },
  });
}
