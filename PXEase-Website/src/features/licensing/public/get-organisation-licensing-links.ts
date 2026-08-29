// cspell:words dtos

import { enforceLicensingServerOnly } from "../server/only";
enforceLicensingServerOnly();

import { getPrincipalLicensingApplication } from "../server/licensing-runtime";
import type { OrganisationLicensingLinksResult } from "./licensing-dtos";

/**
 * Resolves the active server principal and returns only links it may currently
 * follow. Billing-only roles receive no licensing links; members remain scoped
 * to their assignment and own devices by W07 object authorisation.
 */
export function getOrganisationLicensingLinks(): Promise<OrganisationLicensingLinksResult> {
  return getPrincipalLicensingApplication().getOrganisationLicensingLinks();
}
