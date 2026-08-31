import "server-only";

// cspell:words dtos

import type {
  LicenceDeviceListResult,
  MaskedLicenceSummaryResult,
} from "@/features/licensing/public/licensing-dtos";
import type { SafeProblem } from "@/lib/security/safe-problem";

import type { AccountAccessState } from "../access-state";
import type {
  AccountReturnPath,
  DevicesViewModel,
  LicenceViewModel,
  SafeProblemViewModel,
} from "../types";

export type LicensingPageResult<Model> =
  | Readonly<{ state: "ready"; model: Model }>
  | Readonly<{ state: "access"; access: AccountAccessState }>;

type AvailableSummary = NonNullable<
  Extract<MaskedLicenceSummaryResult, { state: "success" }>["data"]["summary"]
>;

type LicensingReadFailure = Exclude<
  MaskedLicenceSummaryResult | LicenceDeviceListResult,
  { readonly state: "success" }
>;

function toProblem(problem: SafeProblem): SafeProblemViewModel {
  return {
    detail: problem.detail,
    requestId: problem.requestId,
    retryable: problem.code === "rate_limited" || problem.code === "temporarily_unavailable",
    title: problem.title,
  };
}

function accessResult(
  result: LicensingReadFailure,
  returnPath: AccountReturnPath,
): Readonly<{ state: "access"; access: AccountAccessState }> | null {
  switch (result.state) {
    case "authentication_required":
    case "session_expired":
      return {
        access: {
          kind: "session_expired",
          signInPath: `/login?returnTo=${encodeURIComponent(returnPath)}`,
        },
        state: "access",
      };
    case "fresh_auth_required":
      return {
        access: {
          kind: "step_up_required",
          requirement: "fresh_auth",
          returnPath,
        },
        state: "access",
      };
    case "mfa_required":
      return {
        access: { kind: "step_up_required", requirement: "mfa", returnPath },
        state: "access",
      };
    case "access_denied":
      return {
        access: { kind: "forbidden", requestId: result.requestId },
        state: "access",
      };
    case "conflict":
    case "error":
    case "rate_limited":
    case "validation_error":
      return null;
    default:
      return unreachable(result);
  }
}

function unreachable(value: never): never {
  throw new Error(`Unsupported licensing result: ${String(value)}`);
}

function planName(plan: AvailableSummary["plan"]): string {
  const names = {
    business: "Business",
    personal: "Personal",
    pro: "Pro",
    trial: "Trial",
  } as const;

  return names[plan];
}

function licenceState(state: AvailableSummary["state"]): LicenceViewModel["state"] {
  return state === "paid_provisioning" ? "provisioning" : state;
}

function unavailableLicence(
  availability: LicenceViewModel["availability"],
  problem: SafeProblemViewModel | null,
): LicenceViewModel {
  return {
    activeActivations: 0,
    activationLimit: 0,
    availability,
    expiresAt: null,
    issuedAt: null,
    lastReconciledAt: null,
    maskedKey: null,
    planName: null,
    policyLabel: null,
    problem,
    revealAllowed: false,
    rotateAllowed: false,
    state: "unavailable",
    updatesThrough: null,
  };
}

function degradedLicence(
  result: LicensingReadFailure,
  returnPath: AccountReturnPath,
): LicensingPageResult<LicenceViewModel> {
  const access = accessResult(result, returnPath);
  if (access !== null) {
    return access;
  }

  return {
    model: unavailableLicence("degraded", toProblem(result.problem)),
    state: "ready",
  };
}

export function toLicencePageModel(
  result: MaskedLicenceSummaryResult,
  returnPath: AccountReturnPath,
): LicensingPageResult<LicenceViewModel> {
  if (result.state !== "success") {
    return degradedLicence(result, returnPath);
  }

  const summary = result.data.summary;
  if (summary === null) {
    return {
      model: unavailableLicence("ready", null),
      state: "ready",
    };
  }
  return {
    model: {
      activeActivations: summary.activeDevices,
      activationLimit: summary.maxDevices,
      availability: "ready",
      expiresAt: summary.expiresAt,
      issuedAt: summary.issuedAt,
      lastReconciledAt: summary.lastReconciledAt,
      maskedKey: summary.maskedKey,
      planName: planName(summary.plan),
      policyLabel: summary.offlineAccess
        ? "Offline use permitted by this policy"
        : "Online validation required by this policy",
      problem: null,
      revealAllowed: result.data.capabilities.canReveal,
      rotateAllowed: result.data.capabilities.canRotate,
      state: licenceState(summary.state),
      updatesThrough: summary.updateCoverageEndsAt,
    },
    state: "ready",
  };
}

function unavailableDevices(
  availability: DevicesViewModel["availability"],
  problem: SafeProblemViewModel | null,
): DevicesViewModel {
  return {
    activationLimit: 0,
    activeCount: 0,
    availability,
    devices: [],
    problem,
  };
}

function degradedDevices(
  result: LicensingReadFailure,
  returnPath: AccountReturnPath,
): LicensingPageResult<DevicesViewModel> {
  const access = accessResult(result, returnPath);
  if (access !== null) {
    return access;
  }

  return {
    model: unavailableDevices("degraded", toProblem(result.problem)),
    state: "ready",
  };
}

export function toDevicesPageModel(
  summaryResult: MaskedLicenceSummaryResult,
  devicesResult: LicenceDeviceListResult,
  returnPath: AccountReturnPath,
  createRequestKey: () => string = () => globalThis.crypto.randomUUID(),
): LicensingPageResult<DevicesViewModel> {
  if (summaryResult.state !== "success") {
    return degradedDevices(summaryResult, returnPath);
  }

  if (devicesResult.state !== "success") {
    return degradedDevices(devicesResult, returnPath);
  }

  if (summaryResult.data.summary === null || devicesResult.data.licence === "absent") {
    return {
      model: unavailableDevices("ready", null),
      state: "ready",
    };
  }

  return {
    model: {
      activationLimit: summaryResult.data.summary.maxDevices,
      activeCount: summaryResult.data.summary.activeDevices,
      availability: "ready",
      devices: devicesResult.data.devices.map((device) => ({
        activatedAt: device.activatedAt,
        architecture: device.architecture ?? "Not available",
        canDeactivate: device.status === "active",
        id: device.deviceId,
        isCurrentDevice: device.isCurrentDevice,
        label: device.label,
        lastSeenAt: device.lastSeenAt,
        platform: device.platform ?? "Not available",
        requestKey: createRequestKey(),
        state: device.status,
      })),
      problem: null,
    },
    state: "ready",
  };
}
