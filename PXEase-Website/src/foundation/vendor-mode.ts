export const vendorModes = ["fake", "sandbox", "live"] as const;

export type VendorMode = (typeof vendorModes)[number];

export interface FoundationRuntimeMode {
  readonly mode: VendorMode;
  readonly usesFakeGateways: boolean;
}

export function resolveFoundationRuntimeMode(mode: VendorMode): FoundationRuntimeMode {
  return Object.freeze({
    mode,
    usesFakeGateways: mode === "fake",
  });
}
