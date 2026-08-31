// cspell:words dtos

import { enforceLicensingServerOnly } from "../server/only";
enforceLicensingServerOnly();

import { getPrincipalLicensingApplication } from "../server/licensing-runtime";
import type { MaskedLicenceSummaryResult } from "./licensing-dtos";

/** Principal and owner scope are resolved server-side on every call. */
export function getMaskedLicenceSummary(): Promise<MaskedLicenceSummaryResult> {
  return getPrincipalLicensingApplication().getMaskedLicenceSummary();
}
