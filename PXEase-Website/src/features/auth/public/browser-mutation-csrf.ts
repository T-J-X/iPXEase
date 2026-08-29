import "server-only";

import { getAuthApplication } from "../server/application-provider";
import { AUTH_CSRF_FIELD_NAME, AUTH_CSRF_HEADER_NAME } from "../server/csrf";

import type { AuthActionResult, AuthProblemResult } from "./action-result";
import type { AuthCsrfPurpose } from "../server/ports";

export interface BrowserMutationCsrfTokenDto {
  readonly fieldName: typeof AUTH_CSRF_FIELD_NAME;
  readonly headerName: typeof AUTH_CSRF_HEADER_NAME;
  readonly token: string;
  readonly expiresAt: string;
}

export type BrowserMutationCsrfTokenResult = AuthActionResult<BrowserMutationCsrfTokenDto>;

export type BrowserMutationCsrfVerification =
  | Readonly<{
      allowed: true;
      requestId: string;
    }>
  | Readonly<{ allowed: false; result: AuthProblemResult }>;

export async function readBrowserMutationCsrfToken(
  purpose: AuthCsrfPurpose,
): Promise<BrowserMutationCsrfTokenResult> {
  return (await getAuthApplication()).readBrowserMutationCsrfToken(purpose);
}

export async function verifyBrowserMutationCsrf(
  request: Request,
  purpose: AuthCsrfPurpose,
): Promise<BrowserMutationCsrfVerification> {
  return (await getAuthApplication()).verifyBrowserMutationCsrf(request, purpose);
}

export { AUTH_CSRF_FIELD_NAME, AUTH_CSRF_HEADER_NAME };
export type { AuthCsrfPurpose };
