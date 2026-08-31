import "server-only";

import { AUTH_RESPONSE_NO_STORE_POLICY } from "@/lib/security/cache-policy";

import {
  AUTH_ACTION_REFERENCE_QUERY_NAME,
  type AuthActionLinkOutcome,
} from "../public/action-link-contract";

export function readAuthActionReference(request: Request): string | null {
  try {
    const url = new URL(request.url);
    const keys = [...url.searchParams.keys()];
    if (keys.length !== 1 || keys[0] !== AUTH_ACTION_REFERENCE_QUERY_NAME) return null;
    const values = url.searchParams.getAll(AUTH_ACTION_REFERENCE_QUERY_NAME);
    return values.length === 1 ? (values[0] ?? null) : null;
  } catch {
    return null;
  }
}

export function createAuthActionRedirect(location: AuthActionLinkOutcome["destination"]): Response {
  return new Response(null, {
    status: 303,
    headers: {
      ...AUTH_RESPONSE_NO_STORE_POLICY.headers,
      Location: location,
      "Referrer-Policy": "no-referrer",
      "X-Content-Type-Options": "nosniff",
    },
  });
}
