"use server";

import { getAuthApplication } from "../server/application-provider";

import type { OAuthConsentActionResult, OAuthConsentRequestResult, OAuthResult } from "./contracts";

export async function readOAuthConsentRequest(): Promise<OAuthConsentRequestResult> {
  return (await getAuthApplication()).readOAuthConsentRequest();
}

export async function submitOAuthConsent(
  _previousState: OAuthConsentActionResult | undefined,
  formData: FormData,
): Promise<OAuthConsentActionResult> {
  return (await getAuthApplication()).submitOAuthConsent(formData);
}

export async function readOAuthResult(): Promise<OAuthResult> {
  return (await getAuthApplication()).readOAuthResult();
}

export type { OAuthConsentActionResult, OAuthConsentRequestResult, OAuthResult };
