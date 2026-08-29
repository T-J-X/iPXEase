import { AUTH_BASE_PATH } from "./config";

export type AuthHttpMethod = "GET" | "POST";

export interface AllowedAuthEndpoint {
  readonly method: AuthHttpMethod;
  readonly path: string;
  readonly purpose: "passkey_authentication" | "passkey_enrolment";
}

/**
 * The generic handler is deny-by-default. Email/password, TOTP, recovery,
 * session management, profile, and organisation mutations are Server Actions
 * so their W07 checks cannot be bypassed through Better Auth's raw endpoints.
 */
export const PUBLIC_BETTER_AUTH_ENDPOINTS = Object.freeze([
  Object.freeze({
    method: "GET",
    path: "/passkey/generate-authenticate-options",
    purpose: "passkey_authentication",
  }),
  Object.freeze({
    method: "POST",
    path: "/passkey/verify-authentication",
    purpose: "passkey_authentication",
  }),
  Object.freeze({
    method: "GET",
    path: "/passkey/generate-register-options",
    purpose: "passkey_enrolment",
  }),
  Object.freeze({
    method: "POST",
    path: "/passkey/verify-registration",
    purpose: "passkey_enrolment",
  }),
] as const satisfies readonly AllowedAuthEndpoint[]);

export const DISABLED_BETTER_AUTH_PATHS = Object.freeze([
  "/sign-up/email",
  "/sign-in/email",
  "/send-verification-email",
  "/verify-email",
  "/request-password-reset",
  "/reset-password",
  "/change-password",
  "/change-email",
  "/update-user",
  "/delete-user",
  "/list-sessions",
  "/revoke-session",
  "/revoke-sessions",
  "/revoke-other-sessions",
  "/passkey/list-user-passkeys",
  "/passkey/delete-passkey",
  "/passkey/update-passkey",
  "/two-factor/enable",
  "/two-factor/disable",
  "/two-factor/get-totp-uri",
  "/two-factor/verify-totp",
  "/two-factor/verify-backup-code",
  "/two-factor/generate-backup-codes",
] as const);

export type AuthRouteDecision =
  | Readonly<{ allowed: true; endpoint: AllowedAuthEndpoint }>
  | Readonly<{
      allowed: false;
      reason: "outside_auth_base" | "method_denied" | "path_denied";
    }>;

function relativeAuthPath(pathname: string): string | null {
  if (pathname === AUTH_BASE_PATH) return "/";
  if (!pathname.startsWith(`${AUTH_BASE_PATH}/`)) return null;
  const path = pathname.slice(AUTH_BASE_PATH.length);
  if (path.includes("\\") || path.includes("//") || /%(?:2f|5c)/iu.test(path)) return null;
  return path;
}

export function authorizeBetterAuthHttpRequest(
  method: string,
  pathname: string,
): AuthRouteDecision {
  const relativePath = relativeAuthPath(pathname);
  if (relativePath === null) {
    return Object.freeze({ allowed: false, reason: "outside_auth_base" });
  }

  const upperMethod = method.toUpperCase();
  if (upperMethod !== "GET" && upperMethod !== "POST") {
    return Object.freeze({ allowed: false, reason: "method_denied" });
  }

  const endpoint = PUBLIC_BETTER_AUTH_ENDPOINTS.find(
    (candidate) => candidate.method === upperMethod && candidate.path === relativePath,
  );
  return endpoint === undefined
    ? Object.freeze({ allowed: false, reason: "path_denied" })
    : Object.freeze({ allowed: true, endpoint });
}

export function isOrganisationHttpPath(pathname: string): boolean {
  const relativePath = relativeAuthPath(pathname);
  return relativePath === "/organization" || relativePath?.startsWith("/organization/") === true;
}
