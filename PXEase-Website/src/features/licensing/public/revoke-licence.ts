// cspell:words dtos

import { enforceLicensingServerOnly } from "../server/only";
enforceLicensingServerOnly();

import { getPrincipalLicensingApplication } from "../server/licensing-runtime";
import type { RevokeLicenceResult } from "./licensing-dtos";

export function revokeLicence(
  input: Readonly<{ requestKey: string }>,
): Promise<RevokeLicenceResult> {
  return getPrincipalLicensingApplication().revokeLicence(input);
}
