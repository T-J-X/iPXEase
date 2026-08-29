// cspell:words dtos

import { enforceLicensingServerOnly } from "../server/only";
enforceLicensingServerOnly();

import { getPrincipalLicensingApplication } from "../server/licensing-runtime";
import type { LicenceDeviceListResult } from "./licensing-dtos";

/** Principal and owner scope are resolved server-side on every call. */
export function listLicenceDevices(): Promise<LicenceDeviceListResult> {
  return getPrincipalLicensingApplication().listLicenceDevices();
}
