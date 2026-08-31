"use server";

import { getAuthApplication } from "../server/application-provider";

import type { RevokeOtherSessionsResult, RevokeSessionResult, SessionsResult } from "./contracts";

export async function listSessions(): Promise<SessionsResult> {
  return (await getAuthApplication()).listSessions();
}

export async function revokeSession(
  _previousState: RevokeSessionResult | undefined,
  formData: FormData,
): Promise<RevokeSessionResult> {
  return (await getAuthApplication()).revokeSession(formData);
}

export async function revokeOtherSessions(
  _previousState?: RevokeOtherSessionsResult,
): Promise<RevokeOtherSessionsResult> {
  return (await getAuthApplication()).revokeOtherSessions();
}

export type { RevokeOtherSessionsResult, RevokeSessionResult, SessionsResult };
