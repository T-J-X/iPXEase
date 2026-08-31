"use server";

// cspell:words Enrollment
import { getAuthApplication } from "../server/application-provider";
import { sanitizeAuthReturnPath } from "@/lib/security/origin";

import type { PasskeySetupStateResult } from "./contracts";

export async function preparePasskeyEnrollment(name: string): Promise<PasskeySetupStateResult> {
  return (await getAuthApplication()).preparePasskeyEnrollment(name);
}

export async function resolvePasskeyReturnPath(returnTo: string): Promise<string> {
  return sanitizeAuthReturnPath(returnTo);
}
