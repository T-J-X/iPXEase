export const CAPABILITY_SWITCH_ENV = {
  checkout: "IPXEASE_CHECKOUT_ENABLED",
  downloads: "IPXEASE_DOWNLOADS_ENABLED",
  licensing: "IPXEASE_LICENSING_ENABLED",
} as const;

export type GuardedCapability = keyof typeof CAPABILITY_SWITCH_ENV;

export interface CapabilitySwitchDecision {
  readonly capability: GuardedCapability;
  readonly enabled: boolean;
  readonly reason: "disabled" | "enabled" | "invalid";
}

/** Missing and malformed switches fail closed. Values are intentionally exact. */
export function readCapabilitySwitch(
  capability: GuardedCapability,
  environment: Readonly<Record<string, string | undefined>>,
): CapabilitySwitchDecision {
  const value = environment[CAPABILITY_SWITCH_ENV[capability]];
  if (value === "true") return { capability, enabled: true, reason: "enabled" };
  if (value === undefined || value === "false") {
    return { capability, enabled: false, reason: "disabled" };
  }
  return { capability, enabled: false, reason: "invalid" };
}

/**
 * This guards new checkout, licence elevation, and download issuance only.
 * Existing-customer grace remains bounded by the licensing producer contract.
 */
export function readCapabilitySwitches(
  environment: Readonly<Record<string, string | undefined>>,
): Readonly<Record<GuardedCapability, CapabilitySwitchDecision>> {
  return {
    checkout: readCapabilitySwitch("checkout", environment),
    downloads: readCapabilitySwitch("downloads", environment),
    licensing: readCapabilitySwitch("licensing", environment),
  };
}
