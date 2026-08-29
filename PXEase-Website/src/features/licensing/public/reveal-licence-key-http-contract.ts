// cspell:words IPXEASE

import type { SensitiveResponsePolicy } from "@/lib/security/cache-policy";
import { IPXEASE_MUTATION_HEADER, IPXEASE_MUTATION_HEADER_VALUE } from "@/lib/security/origin";
import type { SecurityActionState, SafeProblem } from "@/lib/security/safe-problem";

export const LICENCE_REVEAL_ROUTE = "/api/licensing/reveal" as const;

export { IPXEASE_MUTATION_HEADER, IPXEASE_MUTATION_HEADER_VALUE };

export interface RevealLicenceKeyHttpSuccess {
  readonly state: "revealed";
  readonly requestId: string;
  readonly licenceId: string;
  readonly key: string;
  readonly revealedAt: string;
  readonly displayUntil: string;
}

export interface RevealLicenceKeyHttpFailure {
  readonly state: Exclude<SecurityActionState, "success">;
  readonly requestId: string;
  readonly problem: SafeProblem;
}

export type RevealLicenceKeyHttpResponse =
  RevealLicenceKeyHttpSuccess | RevealLicenceKeyHttpFailure;

/** Server helper metadata is intentionally excluded from the JSON schema. */
export type RevealLicenceKeyResponsePolicy = SensitiveResponsePolicy;
