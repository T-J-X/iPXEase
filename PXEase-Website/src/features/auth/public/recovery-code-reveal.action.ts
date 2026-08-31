"use server";

import { getAuthApplication } from "../server/application-provider";

import type { BrowserMutationCsrfTokenResult } from "./browser-mutation-csrf";
import type { RecoveryCodesRevealPurpose } from "./recovery-code-reveal-contract";

export async function prepareRecoveryCodesRevealRequest(
  purpose: RecoveryCodesRevealPurpose,
): Promise<BrowserMutationCsrfTokenResult> {
  if (purpose !== "totp_enrolment" && purpose !== "rotation") {
    throw new Error("Unsupported recovery-code reveal purpose");
  }
  return (await getAuthApplication()).readBrowserMutationCsrfToken(
    `recovery_codes_reveal:${purpose}`,
  );
}

export async function prepareRecoveryCodesRevealStatusRequest(): Promise<BrowserMutationCsrfTokenResult> {
  return (await getAuthApplication()).readBrowserMutationCsrfToken("recovery_codes_reveal:status");
}
