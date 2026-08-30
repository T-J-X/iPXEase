import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, it, vi } from "vitest";

// cspell:words Faccount

vi.mock("next/navigation", () => ({
  useRouter: () => ({ refresh: vi.fn<() => void>() }),
}));

vi.mock("@/features/auth/public/recovery-codes.client", () => ({
  readRecoveryCodesRevealStatus: vi.fn<() => Promise<unknown>>(),
  revealRecoveryCodes: vi.fn<() => Promise<unknown>>(),
}));

vi.mock("@/features/auth/public/security", () => ({
  prepareRecoveryCodeRegeneration: vi.fn<() => Promise<unknown>>(),
}));

import {
  accountOverviewByState,
  activeLicence,
  availableDownloads,
  billingSummary,
  deviceRecords,
  downloadsByUnavailableState,
  emptyDevices,
  entitlementStates,
  noEntitlementOverview,
  securitySummary,
} from "../__fixtures__/account-fixtures";
import { AccountAccessStateView, type AccountAccessState } from "../access-state";
import { AccountBilling } from "../billing-view";
import { AccountDevices } from "../devices-view";
import { AccountDownloads } from "../downloads-view";
import { AccountLicence } from "../licence-view";
import { AccountOverview } from "../overview-view";
import { getEntitlementPresentation } from "../presentation";
import { AccountSecurity } from "../security-view";
import type {
  AccountFormAction,
  BillingViewModel,
  CancellationPreviewViewModel,
  LicenceViewModel,
  PlanChangePreviewViewModel,
} from "../types";

const noOpAction: AccountFormAction = async () => ({
  state: "success",
  requestId: "synthetic-request-reference",
  data: { completed: true, refresh: "none" },
});

const noOpPlanPreviewAction: AccountFormAction<PlanChangePreviewViewModel> = async () => ({
  state: "success",
  requestId: "synthetic-plan-preview-reference",
  data: {
    targetOffer: "pro:annual",
    targetLabel: "Synthetic plan",
    chargeNow: null,
    chargeNowTaxDisclosure: null,
    nextCharge: null,
    nextChargeAt: null,
    nextChargeTaxDisclosure: null,
    effectiveAt: "2030-01-15T10:30:00.000Z",
    expiresAt: "2030-01-15T10:40:00.000Z",
  },
});

const noOpCancellationPreviewAction: AccountFormAction<
  CancellationPreviewViewModel
> = async () => ({
  state: "success",
  requestId: "synthetic-cancel-preview-reference",
  data: {
    accessEndsAt: "2030-02-15T10:30:00.000Z",
    effectiveAt: "2030-02-15T10:30:00.000Z",
    expiresAt: "2030-01-15T10:40:00.000Z",
  },
});

describe("account state rendering", () => {
  it("renders expired, forbidden, offline, error and step-up access states", () => {
    const states: readonly AccountAccessState[] = [
      {
        kind: "step_up_required",
        requirement: "fresh_auth",
        returnPath: "/account/security",
      },
      {
        kind: "step_up_required",
        requirement: "mfa",
        returnPath: "/account/licence",
      },
      {
        kind: "session_expired",
        signInPath: "/login?returnTo=%2Faccount",
      },
      { kind: "forbidden", requestId: "synthetic-forbidden-reference" },
      { kind: "offline", requestId: "synthetic-offline-reference" },
      { kind: "error", requestId: "synthetic-error-reference" },
    ];

    for (const state of states) {
      const html = renderToStaticMarkup(<AccountAccessStateView state={state} />);

      expect(html).not.toContain("undefined");
      expect(html).not.toContain("UNMASKED-SENTINEL");
    }
  });

  it("renders every frozen entitlement state with explicit status copy", () => {
    for (const state of entitlementStates) {
      const html = renderToStaticMarkup(
        <AccountOverview overview={accountOverviewByState[state]} />,
      );

      expect(html).toContain(getEntitlementPresentation(state).label);
      expect(html).not.toContain("undefined");
    }
  });

  it("renders the no-entitlement state without implying access", () => {
    const html = renderToStaticMarkup(<AccountOverview overview={noEntitlementOverview} />);

    expect(html).toContain("No active IPXEase entitlement");
    expect(html).toContain("does not currently have product access");
  });

  it("renders available, paused, recalled, incompatible and ineligible releases", () => {
    for (const model of [availableDownloads, ...downloadsByUnavailableState]) {
      const html = renderToStaticMarkup(
        <AccountDownloads issueDownloadAction={noOpAction} model={model} />,
      );

      expect(html).toContain(model.reason);
      expect(html).not.toContain("undefined");
    }
  });

  it("renders every licence authority state without manufacturing a key", () => {
    const states: readonly LicenceViewModel["state"][] = [
      "provisioning",
      "active",
      "past_due_grace",
      "cancel_scheduled",
      "expired",
      "refunded",
      "chargeback_hold",
      "revoked",
      "manual_review",
      "unavailable",
    ];

    for (const state of states) {
      const html = renderToStaticMarkup(
        <AccountLicence
          licence={{
            ...activeLicence,
            state,
            maskedKey: state === "unavailable" ? null : activeLicence.maskedKey,
            revealAllowed: state === "active",
            rotateAllowed: state === "active",
          }}
          rotateRequestKey="synthetic-rotation-request"
          rotateLicenceAction={noOpAction}
        />,
      );

      expect(html).not.toContain("undefined");
    }
  });

  it("renders device lifecycle and empty states with pseudonymous labels", () => {
    const lifecycleStates = [
      "active",
      "deactivating",
      "deactivated",
      "blocked",
      "unknown",
    ] as const;

    for (const state of lifecycleStates) {
      const html = renderToStaticMarkup(
        <AccountDevices
          deactivateDeviceAction={noOpAction}
          model={{
            ...deviceRecords,
            devices: [{ ...deviceRecords.devices[0]!, state }],
          }}
        />,
      );

      expect(html).toContain("Studio Mac");
      expect(html).not.toContain("00:11:22:33:44:55");
      expect(html).not.toContain("C02-RAW-SERIAL");
    }

    expect(
      renderToStaticMarkup(
        <AccountDevices deactivateDeviceAction={noOpAction} model={emptyDevices} />,
      ),
    ).toContain("No device activations");
  });

  it("renders security records and a calm degraded state", () => {
    const ready = renderToStaticMarkup(
      <AccountSecurity
        changePasswordAction={noOpAction}
        deletePasskeyAction={noOpAction}
        disableTotpAction={noOpAction}
        model={securitySummary}
        revokeOtherSessionsAction={noOpAction}
        revokeSessionAction={noOpAction}
      />,
    );
    const degraded = renderToStaticMarkup(
      <AccountSecurity
        changePasswordAction={noOpAction}
        deletePasskeyAction={noOpAction}
        disableTotpAction={noOpAction}
        model={{
          ...securitySummary,
          availability: "degraded",
          passkeys: [],
          passwordConfigured: null,
          recoveryCodesRemaining: null,
          sessions: [],
          totpEnabled: null,
        }}
        revokeOtherSessionsAction={noOpAction}
        revokeSessionAction={noOpAction}
      />,
    );

    expect(ready).toContain("Current session");
    expect(degraded).toContain("Security changes are paused");
    expect(degraded).toContain("Password state unavailable");
    expect(degraded).not.toContain("No password");
  });

  it("uses verified-email recovery when no current password exists", () => {
    const html = renderToStaticMarkup(
      <AccountSecurity
        changePasswordAction={noOpAction}
        deletePasskeyAction={noOpAction}
        disableTotpAction={noOpAction}
        model={{ ...securitySummary, passwordConfigured: false }}
        revokeOtherSessionsAction={noOpAction}
        revokeSessionAction={noOpAction}
      />,
    );

    expect(html).toContain("verified email recovery");
    expect(html).toContain('href="/forgot-password"');
    expect(html).not.toContain('name="currentPassword"');
  });

  it("renders each billing projection state without browser-supplied authority", () => {
    const statuses: readonly BillingViewModel["status"][] = [
      "unavailable",
      "none",
      "trial",
      "active",
      "past_due",
      "paused",
      "cancel_scheduled",
      "cancelled",
      "refunded",
      "manual_review",
    ];

    for (const status of statuses) {
      const html = renderToStaticMarkup(
        <AccountBilling
          applyCancellationAction={noOpAction}
          applyPlanChangeAction={noOpAction}
          model={{ ...billingSummary, status }}
          openCustomerPortalAction={noOpAction}
          previewCancellationAction={noOpCancellationPreviewAction}
          previewPlanChangeAction={noOpPlanPreviewAction}
        />,
      );

      expect(html).toContain("Browser-supplied");
      expect(html).not.toContain("undefined");
    }
  });
});
