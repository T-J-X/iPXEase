// cspell:words dtos

import { enforceLicensingServerOnly } from "../server/only";
enforceLicensingServerOnly();

import { getPrincipalLicensingApplication } from "../server/licensing-runtime";
import type { RotateLicenceKeyResult } from "./licensing-dtos";

export function rotateLicenceKey(
  input: Readonly<{ requestKey: string }>,
): Promise<RotateLicenceKeyResult> {
  return getPrincipalLicensingApplication().rotateLicenceKey(input);
}
