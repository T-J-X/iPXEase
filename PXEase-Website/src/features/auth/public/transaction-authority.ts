import "server-only";

import type { AuthenticatedPrincipal, FreshAuthContext } from "@/contracts/auth";

import { getAuthApplication } from "../server/application-provider";

import type {
  CurrentAuthenticatedPrincipalResult,
  CurrentOrganisationFreshAuthResult,
  CurrentTrustedRequestNetworkResult,
  OrganisationFreshAuthOperation,
  TrustedRequestNetworkAddress,
} from "./models";

/**
 * Re-resolves the browser session, active membership and canonical W05
 * assurance. No principal or role is accepted from a caller.
 */
export async function resolveCurrentAuthenticatedPrincipal(): Promise<CurrentAuthenticatedPrincipalResult> {
  return (await getAuthApplication()).resolveCurrentAuthenticatedPrincipal();
}

/**
 * Re-runs W07 step-up policy and resolves a purpose-bound, server-issued W05
 * proof for the current session. `operation` must be a server-owned constant.
 */
export async function resolveCurrentOrganisationFreshAuth(
  operation: OrganisationFreshAuthOperation,
): Promise<CurrentOrganisationFreshAuthResult> {
  return (await getAuthApplication()).resolveCurrentOrganisationFreshAuth(operation);
}

/**
 * Returns only the canonical address selected by the trusted per-request
 * platform adapter. Public forwarding headers and caller values are ignored.
 */
export async function resolveCurrentTrustedRequestNetwork(): Promise<CurrentTrustedRequestNetworkResult> {
  return (await getAuthApplication()).resolveCurrentTrustedRequestNetwork();
}

export type {
  AuthenticatedPrincipal,
  CurrentAuthenticatedPrincipalResult,
  CurrentOrganisationFreshAuthResult,
  CurrentTrustedRequestNetworkResult,
  FreshAuthContext,
  OrganisationFreshAuthOperation,
  TrustedRequestNetworkAddress,
};
