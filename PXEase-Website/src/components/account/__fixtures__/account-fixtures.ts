// Production routes import the frozen principal-scoped producer facades. These
// synthetic presentation fixtures are test-only and never replace producer
// DTOs, entitlement checks, or vendor authority.

import type {
  AccountEntitlementState,
  AccountOverviewViewModel,
  BillingViewModel,
  DevicesViewModel,
  DownloadsViewModel,
  EntitlementViewModel,
  LicenceViewModel,
  SecurityViewModel,
} from "../types";

const syntheticNow = "2030-01-15T10:30:00.000Z";
const syntheticLater = "2030-02-15T10:30:00.000Z";

const baseEntitlement: EntitlementViewModel = {
  state: "active",
  planName: "Synthetic individual plan",
  commercialUseLabel: "Synthetic use-right label",
  accessStartsAt: syntheticNow,
  accessEndsAt: syntheticLater,
  updatesThrough: syntheticLater,
  activeActivations: 1,
  activationLimit: 2,
};

export const entitlementStates = [
  "pending_payment",
  "paid_provisioning",
  "trial",
  "active",
  "past_due_grace",
  "cancel_scheduled",
  "cancelled",
  "expired",
  "refunded",
  "chargeback_hold",
  "revoked",
  "manual_review",
] as const satisfies readonly AccountEntitlementState[];

function syntheticOverview(state: AccountEntitlementState): AccountOverviewViewModel {
  return {
    displayName: "Synthetic Account",
    maskedEmail: "a••••••@example.invalid",
    availability: "ready",
    entitlement: {
      ...baseEntitlement,
      state,
      accessStartsAt: state === "trial" ? null : syntheticNow,
    },
    licence: {
      state: state === "paid_provisioning" ? "provisioning" : "active",
      maskedKey: "MASK-••••-TAIL",
      policyLabel: "Synthetic policy",
    },
    release: {
      availability: "available",
      version: "0.0-synthetic",
      publishedAt: syntheticNow,
    },
    problem: null,
  };
}

export const accountOverviewByState = {
  pending_payment: syntheticOverview("pending_payment"),
  paid_provisioning: syntheticOverview("paid_provisioning"),
  trial: syntheticOverview("trial"),
  active: syntheticOverview("active"),
  past_due_grace: syntheticOverview("past_due_grace"),
  cancel_scheduled: syntheticOverview("cancel_scheduled"),
  cancelled: syntheticOverview("cancelled"),
  expired: syntheticOverview("expired"),
  refunded: syntheticOverview("refunded"),
  chargeback_hold: syntheticOverview("chargeback_hold"),
  revoked: syntheticOverview("revoked"),
  manual_review: syntheticOverview("manual_review"),
} satisfies Readonly<Record<AccountEntitlementState, AccountOverviewViewModel>>;

export const noEntitlementOverview: AccountOverviewViewModel = {
  displayName: "Synthetic Account",
  maskedEmail: "a••••••@example.invalid",
  availability: "ready",
  entitlement: null,
  licence: null,
  release: {
    availability: "ineligible",
    version: null,
    publishedAt: null,
  },
  problem: null,
};

export const activeLicence: LicenceViewModel = {
  availability: "ready",
  state: "active",
  planName: "Synthetic individual plan",
  maskedKey: "MASK-••••-TAIL",
  policyLabel: "Synthetic individual policy",
  issuedAt: syntheticNow,
  expiresAt: syntheticLater,
  updatesThrough: syntheticLater,
  activeActivations: 1,
  activationLimit: 2,
  lastReconciledAt: syntheticNow,
  revealAllowed: true,
  rotateAllowed: false,
  problem: null,
};

export const deviceRecords: DevicesViewModel = {
  availability: "ready",
  activeCount: 2,
  activationLimit: 2,
  devices: [
    {
      id: "opaque-device-a",
      requestKey: "synthetic-device-request-a",
      label: "Studio Mac",
      platform: "macOS",
      architecture: "arm64",
      activatedAt: syntheticNow,
      lastSeenAt: syntheticLater,
      state: "active",
      isCurrentDevice: true,
      canDeactivate: true,
    },
    {
      id: "opaque-device-b",
      requestKey: "synthetic-device-request-b",
      label: "Workshop Mac",
      platform: "macOS",
      architecture: "arm64",
      activatedAt: syntheticNow,
      lastSeenAt: null,
      state: "active",
      isCurrentDevice: false,
      canDeactivate: true,
    },
  ],
  problem: null,
};

export const emptyDevices: DevicesViewModel = {
  availability: "ready",
  activeCount: 0,
  activationLimit: 1,
  devices: [],
  problem: null,
};

export const availableDownloads: DownloadsViewModel = {
  availability: "ready",
  releaseState: "available",
  reason: "A synthetic approved release is eligible.",
  artifacts: [
    {
      releaseId: "opaque-release-a",
      version: "0.0-synthetic",
      build: "synthetic-build",
      publishedAt: syntheticNow,
      supportedMacOS: "Synthetic supported range",
      architectures: ["arm64"],
      sizeBytes: 12_345_678,
      sha256: "synthetic-sha256-digest-not-an-artifact-hash",
      verificationLabel: "Synthetic verification",
      releaseNotesPath: "/release-notes/0.0-synthetic",
    },
  ],
  problem: null,
};

export const downloadsByUnavailableState: readonly DownloadsViewModel[] = [
  {
    availability: "ready",
    releaseState: "paused",
    reason: "Synthetic release pause.",
    artifacts: [],
    problem: null,
  },
  {
    availability: "ready",
    releaseState: "recalled",
    reason: "Synthetic release recall.",
    artifacts: [],
    problem: null,
  },
  {
    availability: "ready",
    releaseState: "no_compatible_release",
    reason: "No synthetic compatible release.",
    artifacts: [],
    problem: null,
  },
  {
    availability: "ready",
    releaseState: "ineligible",
    reason: "Synthetic entitlement is not eligible.",
    artifacts: [],
    problem: null,
  },
  {
    availability: "degraded",
    releaseState: "degraded",
    reason: "Synthetic release authority is temporarily unavailable.",
    artifacts: [],
    problem: null,
  },
];

export const billingSummary: BillingViewModel = {
  availability: "ready",
  planName: "Synthetic subscription plan",
  status: "active",
  recurringTotal: "Synthetic localised total",
  billingInterval: "Synthetic interval",
  renewsAt: syntheticLater,
  accessEndsAt: null,
  canOpenPortal: true,
  canChangePlan: true,
  canCancel: true,
  planChangeOptions: [
    {
      id: "pro-annual",
      value: "pro:annual",
      label: "Synthetic Pro annual",
      description: "Synthetic localised total · tax statement",
      disabled: false,
    },
  ],
  history: [
    {
      id: "opaque-invoice-a",
      reference: "SYNTHETIC-001",
      description: "Synthetic billing record",
      issuedAt: syntheticNow,
      total: "Synthetic total",
      status: "paid",
      invoiceAvailable: true,
    },
  ],
  problem: null,
};

export const securitySummary: SecurityViewModel = {
  availability: "ready",
  passwordConfigured: true,
  totpEnabled: true,
  recoveryCodesRemaining: 6,
  passkeys: [
    {
      id: "opaque-passkey-a",
      label: "Personal device passkey",
      createdAt: syntheticNow,
      lastUsedAt: syntheticLater,
    },
  ],
  sessions: [
    {
      id: "opaque-session-current",
      label: "Current browser",
      browser: "Synthetic Browser",
      platform: "Synthetic Platform",
      approximateLocation: "Approximate synthetic region",
      firstSeenAt: syntheticNow,
      lastSeenAt: syntheticLater,
      expiresAt: syntheticLater,
      isCurrent: true,
    },
    {
      id: "opaque-session-other",
      label: "Other browser",
      browser: "Synthetic Browser",
      platform: "Synthetic Platform",
      approximateLocation: null,
      firstSeenAt: syntheticNow,
      lastSeenAt: syntheticLater,
      expiresAt: syntheticLater,
      isCurrent: false,
    },
  ],
  problem: null,
};
