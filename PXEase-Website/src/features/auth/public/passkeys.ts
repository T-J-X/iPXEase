"use server";

import { getAuthApplication } from "../server/application-provider";

import type { PasskeySetupStateResult } from "./contracts";

export async function readPasskeySetupState(): Promise<PasskeySetupStateResult> {
  return (await getAuthApplication()).readPasskeySetupState();
}

export type { PasskeySetupStateResult };
