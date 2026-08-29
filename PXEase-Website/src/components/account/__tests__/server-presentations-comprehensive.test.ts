import { describe, expect, it, vi } from "vitest";

// cspell:words dtos trialing

import type {
  ProfileResult,
  SecuritySummaryResult,
  SessionsResult,
} from "@/features/auth/public/contracts";
import type {
  ProfileDto,
  SecuritySummaryDto,
  SessionSummaryDto,
} from "@/features/auth/public/models";
import type {
  AccountEntitlementOverview,
  EntitlementState,
  GetAccountEntitlementOverviewResult,
} from "@/features/billing/public/get-account-entitlement-overview";
import type {
  GetBillingHistoryResult,
  PublicBillingHistoryItem,
} from "@/features/billing/public/get-billing-history";
import type {
  BillingSummary,
  GetBillingSummaryResult,
} from "@/features/billing/public/get-billing-summary";
import type {
  GetPublicPricingResult,
  PublicPricingOffer,
} from "@/features/billing/public/get-public-pricing";
import type { ProvisioningOutcome } from "@/features/billing/public/outcomes";
import type {
  LicenceDeviceListResult,
  MaskedLicenceSummaryResult,
} from "@/features/licensing/public/licensing-dtos";
import type {
  LicenceDeviceSummary,
  MaskedLicenceSummary,
} from "@/features/licensing/domain/licensing-types";
import type {
  AccountDownloadDTO,
  AccountReleaseMetadata,
} from "@/features/releases/public/account-downloads";
import { getSensitiveResponsePolicy } from "@/lib/security/cache-policy";
import {
  createSafeProblem,
  type SafeProblemCode,
  type SecurityActionState,
} from "@/lib/security/safe-problem";

vi.mock("server-only", () => ({}));

import { toAccountProfileViewModel, toSecurityViewModel } from "../server/auth-presentation";
import { toProfilePageModel, toSecurityPageModel } from "../server/auth-results";
import { toBillingInterruptionAccess, toBillingViewModel } from "../server/billing-presentation";
import { toDownloadsPageModel, toDownloadsViewModel } from "../server/download-presentation";
import { toDevicesPageModel, toLicencePageModel } from "../server/licensing-presentation";
import {
  authoritativePresentationState,
  toOverviewPageModel,
} from "../server/overview-presentation";

const now = "2030-01-15T10:30:00.000Z";
const later = "2030-02-15T10:30:00.000Z";
const responsePolicy = getSensitiveResponsePolicy("account");

const profile = {
  createdAt: now,
  displayName: "Synthetic Account",
  emailVerified: true,
  locale: "en-GB",
  maskedEmail: "s••••••••@example.invalid",
  productUpdatesEnabled: true,
  securityNoticesRequired: true,
  updatedAt: later,
} satisfies ProfileDto;

const security = {
  passkeys: [
    {
      createdAt: now,
      id: "opaque-passkey",
      lastUsedAt: null,
      name: "Primary passkey",
    },
  ],
  passwordConfigured: true,
  recoveryCodes: { lastRegeneratedAt: now, remaining: 5 },
  totp: { enabled: true, enrolledAt: now },
} satisfies SecuritySummaryDto;

const sessions = [
  {
    approximateLocation: null,
    browser: "Synthetic Browser",
    expiresAt: later,
    firstSeenAt: now,
    id: "opaque-session",
    isCurrent: true,
    label: "Current browser",
    lastSeenAt: later,
    platform: "Synthetic Platform",
  },
] satisfies readonly SessionSummaryDto[];

type NonSuccessState = Exclude<SecurityActionState, "success" | "validation_error">;

function failure(
  state: NonSuccessState,
  code: SafeProblemCode,
  requestId = "request-reference-0001",
) {
  return {
    problem: createSafeProblem(code, requestId),
    requestId,
    state,
  };
}

function profileSuccess(): ProfileResult {
  return {
    data: profile,
    requestId: "profile-reference-0001",
    state: "success",
  };
}

function securitySuccess(): SecuritySummaryResult {
  return {
    data: security,
    requestId: "security-reference-0001",
    state: "success",
  };
}

function sessionsSuccess(): SessionsResult {
  return {
    data: sessions,
    requestId: "sessions-reference-0001",
    state: "success",
  };
}

const baseLicenceSummary = {
  activeDevices: 1,
  expiresAt: later,
  issuedAt: now,
  lastReconciledAt: now,
  licenceId: "opaque-licence",
  maskedKey: "MASK-••••-TAIL",
  maxDevices: 3,
  offlineAccess: true,
  plan: "pro",
  provisioningMessage: null,
  state: "active",
  updateCoverageEndsAt: later,
} satisfies MaskedLicenceSummary;

function licenceSummary(
  summary: MaskedLicenceSummary | null = baseLicenceSummary,
  capabilities = { canReveal: true, canRevoke: true, canRotate: true },
): MaskedLicenceSummaryResult {
  return {
    data: { capabilities, responsePolicy, summary },
    requestId: "licence-reference-0001",
    state: "success",
  };
}

const device = {
  activatedAt: now,
  architecture: null,
  deviceId: "opaque-device",
  isCurrentDevice: null,
  label: "Studio Mac",
  lastSeenAt: null,
  platform: null,
  status: "active",
} satisfies LicenceDeviceSummary;

function devicesPresent(
  records: readonly LicenceDeviceSummary[] = [device],
): LicenceDeviceListResult {
  return {
    data: { devices: records, licence: "present", responsePolicy },
    requestId: "devices-reference-0001",
    state: "success",
  };
}

function devicesAbsent(): LicenceDeviceListResult {
  return {
    data: { devices: [], licence: "absent", responsePolicy },
    requestId: "devices-reference-0002",
    state: "success",
  };
}

const release = {
  architectures: ["arm64"],
  canRequestDownload: true,
  knownLimitationIds: [],
  minimumMacOS: "15.0",
  publishedAt: now,
  releaseId: "opaque-release",
  releaseNotesHref: "/release-notes/synthetic",
  sha256: "a".repeat(64),
  sizeBytes: 12_345,
  version: "1.2.3",
} satisfies AccountReleaseMetadata & { canRequestDownload: true };

function availableDownload(source: AccountReleaseMetadata = release): AccountDownloadDTO {
  return { canRequestDownload: true, release: source, state: "available" };
}

function entitlementOverview(
  entitlementState: EntitlementState | null,
  entitlement: ProvisioningOutcome = { state: "active" },
  plan: AccountEntitlementOverview["plan"] = {
    billingTerm: "annual",
    displayName: "Synthetic Pro annual",
    offerKey: "pro",
  },
): AccountEntitlementOverview {
  return {
    accessEndsAt: later,
    cancellationEffectiveAt: null,
    entitlement,
    entitlementState,
    graceEndsAt: null,
    plan,
  };
}

function readyEntitlement(
  entitlementState: EntitlementState | null = "active",
  entitlement: ProvisioningOutcome = { state: "active" },
  plan?: AccountEntitlementOverview["plan"],
): GetAccountEntitlementOverviewResult {
  return {
    overview: entitlementOverview(entitlementState, entitlement, plan),
    state: "ready",
  };
}

function billingSummary(
  subscriptionStatus: BillingSummary["subscriptionStatus"] = "active",
  billingTerm: NonNullable<BillingSummary["plan"]>["billingTerm"] = "annual",
): BillingSummary {
  return {
    cancellationEffectiveAt: null,
    capabilities: {
      allowedPlanChangeOfferCodes: ["personal:one_time", "pro:monthly"],
      canOpenCustomerPortal: true,
      canPreviewCancellation: true,
      canPreviewPlanChange: true,
    },
    currentPeriodEndsAt: later,
    lastReconciledAt: now,
    nextBilledAt: later,
    plan: {
      billingTerm,
      displayName: "Synthetic Pro",
      offerKey: "pro",
    },
    recurringTotal: {
      cadence: billingTerm === "annual" ? "year" : "month",
      formattedTotal: "£99.00",
      taxDisclosure: "Tax included",
    },
    subscriptionStatus,
  };
}

function billingReady(summary = billingSummary()): GetBillingSummaryResult {
  return { state: "ready", summary };
}

const historyItem = {
  description: "Synthetic payment",
  formattedTotal: "£99.00",
  invoiceAvailable: true,
  occurredAt: now,
  reference: "invoice-reference",
  status: "paid",
} satisfies PublicBillingHistoryItem;

function historyReady(
  items: readonly PublicBillingHistoryItem[] = [historyItem],
): GetBillingHistoryResult {
  return { items, nextCursor: null, source: "projection", state: "ready" };
}

function pricingOffer(
  offerKey: PublicPricingOffer["offerKey"] = "personal",
  billingTerm: PublicPricingOffer["billingTerm"] = "one_time",
  cadence: PublicPricingOffer["cadence"] = "once",
): PublicPricingOffer {
  return {
    annualComparison: null,
    availability: "available",
    billingTerm,
    cadence,
    currencyCode: "GBP",
    displayName: "Synthetic offer",
    formattedTotal: "£49.00",
    offerKey,
    priceQualifier: "exact",
    taxDisclosure: { inclusive: true, label: "Tax included" },
  };
}

function pricingSuccess(
  offers: readonly PublicPricingOffer[] = [pricingOffer()],
  source: "paddle" | "catalogue" = "paddle",
): GetPublicPricingResult {
  return source === "paddle"
    ? {
        generatedAt: now,
        locale: "en-GB",
        offers,
        source,
        state: "success",
      }
    : {
        locale: "en-GB",
        offers,
        retryAfterSeconds: 60,
        source,
        state: "fallback",
      };
}

describe("account auth presentation and access mapping", () => {
  it("maps principal-scoped profile, factor, passkey and session records", () => {
    expect(toAccountProfileViewModel(profile)).toMatchObject({
      availability: "ready",
      displayName: "Synthetic Account",
      maskedEmail: "s••••••••@example.invalid",
    });
    expect(toSecurityViewModel(security, sessions)).toMatchObject({
      availability: "ready",
      passkeys: [{ id: "opaque-passkey", label: "Primary passkey" }],
      sessions: [{ id: "opaque-session", isCurrent: true }],
    });
  });

  it.each([
    ["authentication_required", "authentication_required", "session_expired"],
    ["session_expired", "session_expired", "session_expired"],
    ["fresh_auth_required", "fresh_auth_required", "step_up_required"],
    ["mfa_required", "mfa_required", "step_up_required"],
    ["access_denied", "access_denied", "forbidden"],
  ] as const)("maps profile %s to %s access", (state, code, kind) => {
    const result = toProfilePageModel(failure(state, code), "/account/profile");
    expect(result).toMatchObject({ state: "access", access: { kind } });
  });

  it.each([
    ["conflict", "conflict", false],
    ["error", "internal_error", false],
    ["rate_limited", "rate_limited", true],
    ["validation_error", "validation_failed", false],
  ] as const)("fails profile %s into a calm degraded model", (state, code, retryable) => {
    const problem = createSafeProblem(code, "profile-problem-0001");
    const result =
      state === "validation_error"
        ? toProfilePageModel(
            {
              fieldErrors: { displayName: ["invalid"] },
              problem,
              requestId: problem.requestId,
              state,
            },
            "/account/profile",
          )
        : toProfilePageModel(failure(state, code, problem.requestId), "/account/profile");

    expect(result).toMatchObject({
      model: { availability: "degraded", problem: { retryable } },
      state: "ready",
    });
  });

  it("keeps profile locale and preferences on the ready path", () => {
    expect(toProfilePageModel(profileSuccess(), "/account/profile")).toMatchObject({
      model: { locale: "en-GB", productUpdatesEnabled: true },
      state: "ready",
    });
  });

  it.each([
    ["authentication_required", "authentication_required", "session_expired"],
    ["fresh_auth_required", "fresh_auth_required", "step_up_required"],
    ["mfa_required", "mfa_required", "step_up_required"],
    ["access_denied", "access_denied", "forbidden"],
  ] as const)("maps security summary %s before reading sessions", (state, code, kind) => {
    expect(
      toSecurityPageModel(failure(state, code), sessionsSuccess(), "/account/security"),
    ).toMatchObject({ state: "access", access: { kind } });
  });

  it("degrades independently when factor or session projection fails", () => {
    expect(
      toSecurityPageModel(
        failure("rate_limited", "rate_limited"),
        sessionsSuccess(),
        "/account/security",
      ),
    ).toMatchObject({
      model: { availability: "degraded", passkeys: [] },
      state: "ready",
    });
    expect(
      toSecurityPageModel(
        securitySuccess(),
        failure("error", "temporarily_unavailable"),
        "/account/security",
      ),
    ).toMatchObject({
      model: {
        availability: "degraded",
        passkeys: [{ id: "opaque-passkey" }],
        sessions: [],
      },
      state: "ready",
    });
  });

  it("maps session access failures after a successful factor read", () => {
    const result = toSecurityPageModel(
      securitySuccess(),
      failure("session_expired", "session_expired"),
      "/account/security",
    );
    expect(result).toMatchObject({
      state: "access",
      access: { kind: "session_expired" },
    });
  });

  it("combines successful security reads", () => {
    expect(
      toSecurityPageModel(securitySuccess(), sessionsSuccess(), "/account/security"),
    ).toMatchObject({
      model: { availability: "ready", sessions: [{ id: "opaque-session" }] },
      state: "ready",
    });
  });
});

describe("licensing presentation", () => {
  it.each([
    ["trial", "Trial"],
    ["personal", "Personal"],
    ["pro", "Pro"],
    ["business", "Business"],
  ] as const)("maps %s without deriving capabilities", (plan, expectedName) => {
    const result = toLicencePageModel(
      licenceSummary({
        ...baseLicenceSummary,
        offlineAccess: plan !== "business",
        plan,
      }),
      "/account/licence",
    );
    expect(result).toMatchObject({
      model: {
        planName: expectedName,
        revealAllowed: true,
        rotateAllowed: true,
      },
      state: "ready",
    });
  });

  it.each([
    "paid_provisioning",
    "active",
    "past_due_grace",
    "cancel_scheduled",
    "expired",
    "refunded",
    "chargeback_hold",
    "revoked",
    "manual_review",
  ] as const)("preserves authoritative licence state %s", (state) => {
    const result = toLicencePageModel(
      licenceSummary({ ...baseLicenceSummary, state }),
      "/account/licence",
    );
    expect(result).toMatchObject({
      model: { state: state === "paid_provisioning" ? "provisioning" : state },
      state: "ready",
    });
  });

  it("renders explicit no-licence without manufacturing a key", () => {
    expect(toLicencePageModel(licenceSummary(null), "/account/licence")).toMatchObject({
      model: {
        availability: "ready",
        maskedKey: null,
        revealAllowed: false,
        state: "unavailable",
      },
      state: "ready",
    });
  });

  it.each([
    ["authentication_required", "authentication_required", "session_expired"],
    ["session_expired", "session_expired", "session_expired"],
    ["fresh_auth_required", "fresh_auth_required", "step_up_required"],
    ["mfa_required", "mfa_required", "step_up_required"],
    ["access_denied", "access_denied", "forbidden"],
  ] as const)("maps licence read %s to route access", (state, code, kind) => {
    expect(toLicencePageModel(failure(state, code), "/account/licence")).toMatchObject({
      access: { kind },
      state: "access",
    });
  });

  it.each([
    ["conflict", "conflict", false],
    ["error", "temporarily_unavailable", true],
    ["rate_limited", "rate_limited", true],
    ["validation_error", "validation_failed", false],
  ] as const)("degrades a non-access licensing failure %s", (state, code, retryable) => {
    const problem = createSafeProblem(code, "licence-problem-0001");
    const result =
      state === "validation_error"
        ? toLicencePageModel(
            {
              fieldErrors: {},
              problem,
              requestId: problem.requestId,
              state,
            },
            "/account/licence",
          )
        : toLicencePageModel(failure(state, code, problem.requestId), "/account/licence");
    expect(result).toMatchObject({
      model: { availability: "degraded", problem: { retryable } },
      state: "ready",
    });
  });

  it("maps present devices, safe fallbacks and one request key per record", () => {
    const result = toDevicesPageModel(
      licenceSummary(),
      devicesPresent([
        device,
        {
          ...device,
          architecture: "arm64",
          deviceId: "opaque-device-2",
          platform: "macOS",
          status: "deactivated",
        },
      ]),
      "/account/devices",
      () => "synthetic-request-key",
    );
    expect(result).toMatchObject({
      model: {
        activeCount: 1,
        devices: [
          {
            architecture: "Not available",
            canDeactivate: true,
            platform: "Not available",
            requestKey: "synthetic-request-key",
          },
          { canDeactivate: false, state: "deactivated" },
        ],
      },
      state: "ready",
    });
  });

  it("treats either absent discriminator as no licence devices", () => {
    expect(
      toDevicesPageModel(licenceSummary(null), devicesPresent(), "/account/devices"),
    ).toMatchObject({ model: { devices: [] }, state: "ready" });
    expect(toDevicesPageModel(licenceSummary(), devicesAbsent(), "/account/devices")).toMatchObject(
      { model: { devices: [] }, state: "ready" },
    );
  });

  it("stops on summary and device read failures independently", () => {
    expect(
      toDevicesPageModel(
        failure("session_expired", "session_expired"),
        devicesPresent(),
        "/account/devices",
      ),
    ).toMatchObject({ state: "access", access: { kind: "session_expired" } });
    expect(
      toDevicesPageModel(
        licenceSummary(),
        failure("rate_limited", "rate_limited"),
        "/account/devices",
      ),
    ).toMatchObject({
      model: { availability: "degraded", problem: { retryable: true } },
      state: "ready",
    });
  });
});

describe("download presentation", () => {
  it("maps approved release metadata with bounded compatibility copy", () => {
    expect(toDownloadsViewModel(availableDownload())).toMatchObject({
      artifacts: [{ supportedMacOS: "15.0 or later", version: "1.2.3" }],
      releaseState: "available",
    });
    expect(
      toDownloadsViewModel(availableDownload({ ...release, maximumMacOS: "16.9" })),
    ).toMatchObject({ artifacts: [{ supportedMacOS: "15.0–16.9" }] });
  });

  it.each([
    { canRequestDownload: false, noticeId: "pause", release, state: "paused" },
    {
      canRequestDownload: false,
      noticeId: "recall",
      release,
      state: "recalled",
    },
    { canRequestDownload: false, currentRelease: null, state: "no-compatible" },
    { canRequestDownload: false, state: "degraded" },
  ] satisfies readonly AccountDownloadDTO[])(
    "maps $state without issuing an artifact",
    (source) => {
      expect(toDownloadsViewModel(source).artifacts).toEqual([]);
    },
  );

  it.each([
    "authentication-required",
    "access-denied",
    "no-entitlement",
    "expired",
    "revoked",
  ] as const)("maps ineligible reason %s explicitly", (reason) => {
    expect(
      toDownloadsViewModel({
        canRequestDownload: false,
        reason,
        state: "ineligible",
      }).reason,
    ).not.toHaveLength(0);
  });

  it("converts authentication and authorisation failures to access states", () => {
    expect(
      toDownloadsPageModel({
        canRequestDownload: false,
        reason: "authentication-required",
        state: "ineligible",
      }),
    ).toMatchObject({ state: "access", access: { kind: "session_expired" } });
    expect(
      toDownloadsPageModel({
        canRequestDownload: false,
        reason: "access-denied",
        state: "ineligible",
      }),
    ).toMatchObject({ state: "access", access: { kind: "forbidden" } });
    expect(
      toDownloadsPageModel({
        canRequestDownload: false,
        reason: "expired",
        state: "ineligible",
      }),
    ).toMatchObject({ state: "ready", model: { releaseState: "ineligible" } });
  });
});

describe("authoritative account overview", () => {
  it("only applies the trial label to an authoritative active entitlement", () => {
    expect(authoritativePresentationState(entitlementOverview("active"), true)).toBe("trial");
    expect(authoritativePresentationState(entitlementOverview("expired"), true)).toBe("expired");
    expect(authoritativePresentationState(entitlementOverview(null), true)).toBeNull();
  });

  it("stops profile and licence access before projecting the overview", () => {
    expect(
      toOverviewPageModel(
        failure("session_expired", "session_expired"),
        readyEntitlement(),
        licenceSummary(),
        availableDownload(),
      ),
    ).toMatchObject({ state: "access", access: { kind: "session_expired" } });
    expect(
      toOverviewPageModel(
        profileSuccess(),
        readyEntitlement(),
        failure("mfa_required", "mfa_required"),
        availableDownload(),
      ),
    ).toMatchObject({ state: "access", access: { kind: "step_up_required" } });
  });

  it.each(["available", "paused", "recalled", "no-compatible", "ineligible", "degraded"] as const)(
    "maps compact release state %s",
    (state) => {
      const download: AccountDownloadDTO =
        state === "available"
          ? availableDownload()
          : state === "paused"
            ? { canRequestDownload: false, noticeId: "pause", release, state }
            : state === "recalled"
              ? { canRequestDownload: false, noticeId: "recall", release, state }
              : state === "no-compatible"
                ? { canRequestDownload: false, currentRelease: release, state }
                : state === "ineligible"
                  ? { canRequestDownload: false, reason: "no-entitlement", state }
                  : { canRequestDownload: false, state };
      const result = toOverviewPageModel(
        profileSuccess(),
        readyEntitlement(),
        licenceSummary(),
        download,
      );
      expect(result).toMatchObject({ state: "ready", model: { release: {} } });
    },
  );

  it("fails closed for degraded and manual-review entitlement authority", () => {
    expect(
      toOverviewPageModel(
        profileSuccess(),
        {
          retryable: true,
          state: "degraded",
          supportReference: "billing-degraded-0001",
        },
        licenceSummary(),
        availableDownload(),
      ),
    ).toMatchObject({
      model: {
        availability: "degraded",
        entitlement: null,
        problem: { retryable: true },
      },
      state: "ready",
    });
    expect(
      toOverviewPageModel(
        profileSuccess(),
        {
          overview: entitlementOverview("chargeback_hold"),
          state: "manual_review",
          supportReference: "billing-review-0001",
        },
        licenceSummary(),
        availableDownload(),
      ),
    ).toMatchObject({
      model: {
        entitlement: { state: "chargeback_hold" },
        problem: { retryable: false },
      },
      state: "ready",
    });
    expect(
      toOverviewPageModel(
        profileSuccess(),
        {
          overview: entitlementOverview("manual_review"),
          state: "manual_review",
          supportReference: "billing-review-0002",
        },
        licenceSummary(),
        availableDownload(),
      ),
    ).toMatchObject({
      model: { entitlement: { state: "manual_review" } },
      state: "ready",
    });
  });

  it("does not infer access when the authoritative entitlement is absent or unhealthy", () => {
    expect(
      toOverviewPageModel(
        profileSuccess(),
        readyEntitlement(null, { state: "not_entitled" }, null),
        licenceSummary(null),
        {
          canRequestDownload: false,
          reason: "no-entitlement",
          state: "ineligible",
        },
      ),
    ).toMatchObject({
      model: { availability: "ready", entitlement: null, licence: null },
      state: "ready",
    });
    expect(
      toOverviewPageModel(
        profileSuccess(),
        readyEntitlement(null, {
          retryable: true,
          state: "degraded",
          supportReference: "projection-degraded-0001",
        }),
        licenceSummary(),
        availableDownload(),
      ),
    ).toMatchObject({
      model: { entitlement: null, problem: { retryable: true } },
      state: "ready",
    });
    expect(
      toOverviewPageModel(
        profileSuccess(),
        readyEntitlement(null, {
          state: "manual_review",
          supportReference: "projection-review-0001",
        }),
        licenceSummary(),
        availableDownload(),
      ),
    ).toMatchObject({
      model: { entitlement: null, problem: {} },
      state: "ready",
    });
  });

  it("keeps authoritative state and dates separate from licence projection facts", () => {
    const result = toOverviewPageModel(
      profileSuccess(),
      readyEntitlement("cancel_scheduled", {
        state: "manual_review",
        supportReference: "projection-review-0002",
      }),
      licenceSummary({ ...baseLicenceSummary, plan: "trial", state: "active" }),
      availableDownload(),
    );
    expect(result).toMatchObject({
      model: {
        entitlement: {
          accessEndsAt: later,
          state: "cancel_scheduled",
          updatesThrough: later,
        },
        problem: { retryable: false },
      },
      state: "ready",
    });
  });
});

describe("billing presentation", () => {
  it.each([
    ["unauthenticated", "session_expired"],
    ["session_expired", "session_expired"],
    ["fresh_auth_required", "step_up_required"],
    ["mfa_required", "step_up_required"],
    ["forbidden", "forbidden"],
    ["object_not_found_or_forbidden", "forbidden"],
    ["invalid_request", "error"],
  ] as const)("maps billing interruption %s to %s", (billingFailure, kind) => {
    expect(
      toBillingInterruptionAccess(
        { failure: billingFailure, state: "interrupted" },
        "/account/billing",
      ),
    ).toMatchObject({ kind });
  });

  it("returns a fail-closed unavailable model for summary degradation", () => {
    expect(
      toBillingViewModel(
        {
          retryable: true,
          state: "degraded",
          supportReference: "billing-summary-0001",
        },
        historyReady(),
        pricingSuccess(),
        readyEntitlement(),
      ),
    ).toMatchObject({
      availability: "degraded",
      canCancel: false,
      canChangePlan: false,
      canOpenPortal: false,
      problem: { retryable: true },
      status: "unavailable",
    });
  });

  it.each([
    ["none", "none"],
    ["trialing", "trial"],
    ["active", "active"],
    ["past_due", "past_due"],
    ["paused", "paused"],
    ["canceled", "cancelled"],
    ["manual_review", "manual_review"],
  ] as const)("maps subscription %s to %s", (subscriptionStatus, expected) => {
    const result = toBillingViewModel(
      billingReady(billingSummary(subscriptionStatus)),
      historyReady(),
      pricingSuccess(),
      readyEntitlement("active"),
    );
    expect(result.status).toBe(expected);
  });

  it.each([
    ["cancel_scheduled", "cancel_scheduled"],
    ["refunded", "refunded"],
    ["chargeback_hold", "manual_review"],
    ["manual_review", "manual_review"],
  ] as const)("gives authoritative entitlement %s billing precedence", (state, expected) => {
    expect(
      toBillingViewModel(billingReady(), historyReady(), pricingSuccess(), readyEntitlement(state))
        .status,
    ).toBe(expected);
  });

  it("honours the outer manual-review result", () => {
    expect(
      toBillingViewModel(billingReady(), historyReady(), pricingSuccess(), {
        overview: entitlementOverview("active"),
        state: "manual_review",
        supportReference: "entitlement-review-0001",
      }).status,
    ).toBe("manual_review");
  });

  it.each([
    ["one_time", "One-time purchase"],
    ["monthly", "Monthly"],
    ["annual", "Annual"],
  ] as const)("maps %s interval", (term, label) => {
    expect(
      toBillingViewModel(
        billingReady(billingSummary("active", term)),
        historyReady(),
        pricingSuccess(),
        readyEntitlement(),
      ).billingInterval,
    ).toBe(label);
  });

  it("keeps absent plan and recurring total explicit", () => {
    const summary = {
      ...billingSummary("none"),
      plan: null,
      recurringTotal: null,
    } satisfies BillingSummary;
    expect(
      toBillingViewModel(
        billingReady(summary),
        historyReady([]),
        { locale: "en-GB", state: "loading" },
        readyEntitlement(null),
      ),
    ).toMatchObject({
      billingInterval: null,
      history: [],
      planName: null,
      planChangeOptions: [],
      recurringTotal: null,
    });
  });

  it("maps history and prioritises manual-review, history and pricing problems", () => {
    const manual = toBillingViewModel(
      {
        state: "manual_review",
        summary: billingSummary(),
        supportReference: "summary-review-0001",
      },
      {
        retryable: true,
        state: "degraded",
        supportReference: "history-degraded-0001",
      },
      {
        retryable: true,
        state: "error",
        supportReference: "pricing-degraded-0001",
      },
      readyEntitlement(),
    );
    expect(manual).toMatchObject({
      availability: "degraded",
      history: [],
      problem: { requestId: "summary-review-0001", retryable: false },
    });

    const historyFailure = toBillingViewModel(
      billingReady(),
      {
        retryable: true,
        state: "degraded",
        supportReference: "history-degraded-0002",
      },
      {
        retryable: true,
        state: "error",
        supportReference: "pricing-degraded-0002",
      },
      readyEntitlement(),
    );
    expect(historyFailure.problem?.requestId).toBe("history-degraded-0002");

    const pricingFailure = toBillingViewModel(
      billingReady(),
      historyReady(),
      {
        retryable: true,
        state: "error",
        supportReference: "pricing-degraded-0003",
      },
      readyEntitlement(),
    );
    expect(pricingFailure.problem).toMatchObject({
      requestId: "pricing-degraded-0003",
      retryable: true,
    });
  });

  it("creates only server-allowlisted plan options", () => {
    const offers = [
      pricingOffer("personal", "one_time", "once"),
      { ...pricingOffer("pro", "monthly", "month"), priceQualifier: "from" },
      pricingOffer("pro", "annual", "year"),
      pricingOffer("personal", "annual", "year"),
    ] satisfies readonly PublicPricingOffer[];
    const result = toBillingViewModel(
      billingReady(),
      historyReady(),
      pricingSuccess(offers),
      readyEntitlement(),
    );
    expect(result.planChangeOptions).toHaveLength(2);
    expect(result.planChangeOptions).toEqual([
      expect.objectContaining({ disabled: false, value: "personal:one_time" }),
      expect.objectContaining({ disabled: false, value: "pro:monthly" }),
    ]);
    expect(result.canChangePlan).toBe(true);
  });

  it("shows catalogue options disabled when exact account authority is absent", () => {
    const summary = {
      ...billingSummary(),
      capabilities: {
        allowedPlanChangeOfferCodes: [],
        canOpenCustomerPortal: true,
        canPreviewCancellation: true,
        canPreviewPlanChange: true,
      },
    } satisfies BillingSummary;
    const result = toBillingViewModel(
      billingReady(summary),
      historyReady(),
      pricingSuccess([pricingOffer()], "catalogue"),
      readyEntitlement(),
    );
    expect(result).toMatchObject({
      canChangePlan: false,
      planChangeOptions: [{ disabled: true }],
    });
  });

  it.each([
    {
      requestedLocale: "fr-FR",
      state: "unsupported_locale",
      supportedLocales: ["en-GB"],
    },
    { locale: "en-GB", state: "loading" },
  ] satisfies readonly GetPublicPricingResult[])(
    "keeps $state plan controls disabled",
    (pricing) => {
      expect(
        toBillingViewModel(billingReady(), historyReady(), pricing, readyEntitlement())
          .planChangeOptions,
      ).toEqual([]);
    },
  );
});
