import "server-only";

import { getAuthApplication } from "../server/application-provider";

import type { CurrentAuthPrincipalResult } from "./models";

/** Freshly resolves the session and live active-organisation membership. */
export async function resolveCurrentAuthPrincipal(): Promise<CurrentAuthPrincipalResult> {
  return (await getAuthApplication()).resolveCurrentPrincipal();
}

export type { CurrentAuthPrincipalResult };
