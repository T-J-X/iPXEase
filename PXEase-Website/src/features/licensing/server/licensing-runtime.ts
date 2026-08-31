import { enforceLicensingServerOnly } from "./only";
enforceLicensingServerOnly();

import type { PrincipalLicensingApplication } from "../application/principal-licensing-service";

let application: PrincipalLicensingApplication | null = null;

/**
 * Integration seam for the W05/W07-backed server composition root.
 * Account and release consumers import the public functions, never this installer.
 */
export function installPrincipalLicensingApplication(
  nextApplication: PrincipalLicensingApplication,
): void {
  if (application !== null && application !== nextApplication) {
    throw new Error("The principal licensing application is already installed");
  }
  application = nextApplication;
}

export function getPrincipalLicensingApplication(): PrincipalLicensingApplication {
  if (application === null) {
    throw new Error("The principal licensing application has not been installed");
  }
  return application;
}
