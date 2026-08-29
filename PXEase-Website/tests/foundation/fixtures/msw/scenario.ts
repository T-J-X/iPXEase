export interface VendorScenario {
  readonly authStatus: "authenticated" | "anonymous" | "expired";
  readonly responseDelayMilliseconds: number;
  readonly paddleStatus: number;
  readonly keygenStatus: number;
  readonly resendStatus: number;
  readonly artifactStatus: number;
}

const defaults: VendorScenario = {
  authStatus: "authenticated",
  responseDelayMilliseconds: 0,
  paddleStatus: 200,
  keygenStatus: 200,
  resendStatus: 202,
  artifactStatus: 200,
};

let currentScenario: VendorScenario = defaults;

export function getVendorScenario(): VendorScenario {
  return currentScenario;
}

export function setVendorScenario(overrides: Partial<VendorScenario>): VendorScenario {
  currentScenario = Object.freeze({ ...currentScenario, ...overrides });
  return currentScenario;
}

export function resetVendorScenario(): void {
  currentScenario = defaults;
}
