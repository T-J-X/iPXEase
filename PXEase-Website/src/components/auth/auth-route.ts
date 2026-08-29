import { sanitizeAuthReturnPath } from "@/lib/security/origin";

export type AuthRouteSearchParams = Promise<
  Record<string, string | string[] | undefined>
>;

function firstValue(value: string | string[] | undefined): string | undefined {
  return Array.isArray(value) ? value[0] : value;
}

/**
 * W07 owns the return-path allowlist. W12 never decodes, normalises, or accepts
 * a redirect independently.
 *
 * ASVS V1.2.2 / V3.7.2: dynamic redirects use an allowlisted safe protocol and
 * destination. ASVS V14.2.1: authentication secrets never enter these URLs.
 */
export function authReturnPath(
  params: Record<string, string | string[] | undefined>,
): string {
  return sanitizeAuthReturnPath(firstValue(params.returnTo));
}

export function authPathWithReturnTo(path: string, returnTo: string): string {
  const query = new URLSearchParams({ returnTo });
  return `${path}?${query.toString()}`;
}
