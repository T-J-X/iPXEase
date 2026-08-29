import { enforceLicensingServerOnly } from "./only";
enforceLicensingServerOnly();

export interface LicensingHttpRuntime {
  readonly trustedOrigins: readonly string[];
  readonly allowHttpLocalhost: boolean;
  getRequestId(): Promise<string>;
}

let runtime: LicensingHttpRuntime | null = null;

export function installLicensingHttpRuntime(nextRuntime: LicensingHttpRuntime): void {
  if (runtime !== null && runtime !== nextRuntime) {
    throw new Error("The licensing HTTP runtime is already installed");
  }
  runtime = Object.freeze({
    ...nextRuntime,
    trustedOrigins: Object.freeze([...nextRuntime.trustedOrigins]),
  });
}

export function getLicensingHttpRuntime(): LicensingHttpRuntime {
  if (runtime === null) throw new Error("The licensing HTTP runtime has not been installed");
  return runtime;
}
