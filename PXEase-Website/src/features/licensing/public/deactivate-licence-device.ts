// cspell:words dtos

import { enforceLicensingServerOnly } from "../server/only";
enforceLicensingServerOnly();

import { getPrincipalLicensingApplication } from "../server/licensing-runtime";
import type { DeactivateLicenceDeviceResult } from "./licensing-dtos";

export function deactivateLicenceDevice(
  input: Readonly<{ deviceId: string; requestKey: string }>,
): Promise<DeactivateLicenceDeviceResult> {
  return getPrincipalLicensingApplication().deactivateLicenceDevice(input);
}
