import "server-only";

import { getAuthApplication } from "../server/application-provider";

import type { OrganisationActorContext } from "./models";

/** Returns null unless a verified browser session was freshly resolved. */
export async function getOrganisationActorContext(): Promise<OrganisationActorContext | null> {
  return (await getAuthApplication()).resolveOrganisationActorContext();
}

export type { OrganisationActorContext };
