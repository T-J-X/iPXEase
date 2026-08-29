// cspell:words dtos

import { enforceLicensingServerOnly } from "../server/only";
enforceLicensingServerOnly();

import { getPrincipalLicensingApplication } from "../server/licensing-runtime";
import type { PrincipalDownloadEntitlementResult } from "./licensing-dtos";

/**
 * Resolves and re-authorises the current server principal. There is deliberately
 * no principal, owner, entitlement, or vendor identifier in this signature.
 */
export function getDownloadEntitlement(): Promise<PrincipalDownloadEntitlementResult> {
  return getPrincipalLicensingApplication().getDownloadEntitlement();
}
