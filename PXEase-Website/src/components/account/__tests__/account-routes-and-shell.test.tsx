import { readFileSync } from "node:fs";
import { resolve } from "node:path";

import type { ReactNode } from "react";
import { renderToStaticMarkup } from "react-dom/server";

import { cleanup, fireEvent, render, screen } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import { getSensitiveResponsePolicy } from "@/lib/security/cache-policy";
import { createSafeProblem } from "@/lib/security/safe-problem";

const mocks = vi.hoisted(() => ({
  captureBillingInterruption: vi.fn<(operation: () => Promise<unknown>) => Promise<unknown>>(),
  getAccountEntitlementOverview: vi.fn<() => Promise<unknown>>(),
  getBillingHistory: vi.fn<() => Promise<unknown>>(),
  getBillingSummary: vi.fn<() => Promise<unknown>>(),
  getCurrentAccountDownload: vi.fn<() => Promise<unknown>>(),
  getMaskedLicenceSummary: vi.fn<() => Promise<unknown>>(),
  getPublicPricing: vi.fn<(...args: unknown[]) => Promise<unknown>>(),
  headers: vi.fn<() => Promise<Headers>>(),
  listLicenceDevices: vi.fn<() => Promise<unknown>>(),
  listSessions: vi.fn<() => Promise<unknown>>(),
  noOpAction: vi.fn<(...args: unknown[]) => Promise<unknown>>(async () => ({
    data: { completed: true, refresh: "none" },
    requestId: "route-action-0001",
    state: "success",
  })),
  notFound: vi.fn<() => never>(),
  pathname: vi.fn<() => string>(),
  readProfile: vi.fn<() => Promise<unknown>>(),
  readSecuritySummary: vi.fn<() => Promise<unknown>>(),
  refresh: vi.fn<() => void>(),
}));

vi.mock("server-only", () => ({}));
vi.mock("next/headers", () => ({ headers: mocks.headers }));
vi.mock("next/navigation", () => ({
  notFound: mocks.notFound,
  usePathname: mocks.pathname,
  useRouter: () => ({ refresh: mocks.refresh }),
}));
vi.mock("@/features/auth/public/profile", () => ({
  readProfile: mocks.readProfile,
}));
vi.mock("@/features/auth/public/recovery-codes.client", () => ({
  readRecoveryCodesRevealStatus: vi.fn<() => Promise<unknown>>(),
  revealRecoveryCodes: vi.fn<() => Promise<unknown>>(),
}));
vi.mock("@/features/auth/public/security", () => ({
  prepareRecoveryCodeRegeneration: vi.fn<() => Promise<unknown>>(),
  readSecuritySummary: mocks.readSecuritySummary,
}));
vi.mock("@/features/auth/public/sessions", () => ({
  listSessions: mocks.listSessions,
}));
vi.mock("@/features/billing/public/billing-interruption", () => ({
  captureBillingInterruption: mocks.captureBillingInterruption,
}));
vi.mock("@/features/billing/public/get-account-entitlement-overview", () => ({
  getAccountEntitlementOverview: mocks.getAccountEntitlementOverview,
}));
vi.mock("@/features/billing/public/get-billing-history", () => ({
  getBillingHistory: mocks.getBillingHistory,
}));
vi.mock("@/features/billing/public/get-billing-summary", () => ({
  getBillingSummary: mocks.getBillingSummary,
}));
vi.mock("@/features/billing/public/get-public-pricing", () => ({
  getPublicPricing: mocks.getPublicPricing,
}));
vi.mock("@/features/licensing/public/get-masked-licence-summary", () => ({
  getMaskedLicenceSummary: mocks.getMaskedLicenceSummary,
}));
vi.mock("@/features/licensing/public/list-licence-devices", () => ({
  listLicenceDevices: mocks.listLicenceDevices,
}));
vi.mock("@/features/releases/public/account-download-actions", () => ({
  getCurrentAccountDownload: mocks.getCurrentAccountDownload,
}));
vi.mock("@/components/account/server/auth-actions", () => ({
  changeAccountPasswordAction: mocks.noOpAction,
  deleteAccountPasskeyAction: mocks.noOpAction,
  disableAccountTotpAction: mocks.noOpAction,
  requestAccountEmailChangeAction: mocks.noOpAction,
  revokeAccountSessionAction: mocks.noOpAction,
  revokeOtherAccountSessionsAction: mocks.noOpAction,
  updateAccountProfileAction: mocks.noOpAction,
}));
vi.mock("@/components/account/server/billing-actions", () => ({
  applyAccountCancellationAction: mocks.noOpAction,
  applyAccountPlanChangeAction: mocks.noOpAction,
  openAccountCustomerPortalAction: mocks.noOpAction,
  previewAccountCancellationAction: mocks.noOpAction,
  previewAccountPlanChangeAction: mocks.noOpAction,
}));
vi.mock("@/components/account/server/download-actions", () => ({
  issueAccountDownloadAction: mocks.noOpAction,
}));
vi.mock("@/components/account/server/licensing-actions", () => ({
  deactivateAccountDeviceAction: mocks.noOpAction,
  rotateAccountLicenceAction: mocks.noOpAction,
}));

import RootLayout from "../../../app/layout";
import AccountBillingPage from "../../../app/account/billing/page";
import AccountDevicesPage from "../../../app/account/devices/page";
import AccountDownloadsPage from "../../../app/account/downloads/page";
import AccountError from "../../../app/account/error";
import AccountLayout from "../../../app/account/layout";
import AccountLicencePage from "../../../app/account/licence/page";
import AccountLoading from "../../../app/account/loading";
import AccountOverviewPage from "../../../app/account/page";
import AccountProfilePage from "../../../app/account/profile/page";
import AccountSecurityPage from "../../../app/account/security/page";
import OrganisationAccountLoading from "../../../app/account/organisation/loading";
import { AccountProfile } from "../profile-view";
import type { AccountFormAction, AccountProfileViewModel } from "../types";

const now = "2030-01-15T10:30:00.000Z";
const later = "2030-02-15T10:30:00.000Z";
const responsePolicy = getSensitiveResponsePolicy("account");

const profileSuccess = {
  data: {
    createdAt: now,
    displayName: "Synthetic Account",
    emailVerified: true,
    locale: "en-GB",
    maskedEmail: "s••••••••@example.invalid",
    productUpdatesEnabled: true,
    securityNoticesRequired: true,
    updatedAt: later,
  },
  requestId: "route-profile-0001",
  state: "success",
};

const profileExpiredProblem = createSafeProblem("session_expired", "route-profile-expired-0001");
const profileExpired = {
  problem: profileExpiredProblem,
  requestId: "route-profile-expired-0001",
  state: "session_expired",
};

const entitlementReady = {
  overview: {
    accessEndsAt: later,
    cancellationEffectiveAt: null,
    entitlement: { state: "active" },
    entitlementState: "active",
    graceEndsAt: null,
    plan: {
      billingTerm: "annual",
      displayName: "Synthetic Pro",
      offerKey: "pro",
    },
  },
  state: "ready",
};

const licenceReady = {
  data: {
    capabilities: { canReveal: true, canRevoke: true, canRotate: true },
    responsePolicy,
    summary: {
      activeDevices: 1,
      expiresAt: later,
      issuedAt: now,
      lastReconciledAt: now,
      licenceId: "opaque-licence",
      maskedKey: "MASK-••••-TAIL",
      maxDevices: 2,
      offlineAccess: true,
      plan: "pro",
      provisioningMessage: null,
      state: "active",
      updateCoverageEndsAt: later,
    },
  },
  requestId: "route-licence-0001",
  state: "success",
};

const licenceExpiredProblem = createSafeProblem("session_expired", "route-licence-expired-0001");
const licenceExpired = {
  problem: licenceExpiredProblem,
  requestId: "route-licence-expired-0001",
  state: "session_expired",
};

const devicesReady = {
  data: {
    devices: [
      {
        activatedAt: now,
        architecture: "arm64",
        deviceId: "opaque-device",
        isCurrentDevice: true,
        label: "Studio Mac",
        lastSeenAt: later,
        platform: "macOS",
        status: "active",
      },
    ],
    licence: "present",
    responsePolicy,
  },
  requestId: "route-devices-0001",
  state: "success",
};

const release = {
  architectures: ["arm64"],
  knownLimitationIds: [],
  minimumMacOS: "15.0",
  publishedAt: now,
  releaseId: "opaque-release",
  releaseNotesHref: "/release-notes/synthetic",
  sha256: "a".repeat(64),
  sizeBytes: 12_345,
  version: "1.2.3",
};

const downloadReady = {
  canRequestDownload: true,
  release,
  state: "available",
};

const billingSummaryReady = {
  state: "ready",
  summary: {
    cancellationEffectiveAt: null,
    capabilities: {
      allowedPlanChangeOfferCodes: ["personal:one_time"],
      canOpenCustomerPortal: true,
      canPreviewCancellation: true,
      canPreviewPlanChange: true,
    },
    currentPeriodEndsAt: later,
    lastReconciledAt: now,
    nextBilledAt: later,
    plan: {
      billingTerm: "annual",
      displayName: "Synthetic Pro",
      offerKey: "pro",
    },
    recurringTotal: {
      cadence: "year",
      formattedTotal: "£99.00",
      taxDisclosure: "Tax included",
    },
    subscriptionStatus: "active",
  },
};

const billingHistoryReady = {
  items: [],
  nextCursor: null,
  source: "projection",
  state: "ready",
};

const pricingReady = {
  generatedAt: now,
  locale: "en-GB",
  offers: [
    {
      annualComparison: null,
      availability: "available",
      billingTerm: "one_time",
      cadence: "once",
      currencyCode: "GBP",
      displayName: "Synthetic Personal",
      formattedTotal: "£49.00",
      offerKey: "personal",
      priceQualifier: "exact",
      taxDisclosure: { inclusive: true, label: "Tax included" },
    },
  ],
  source: "paddle",
  state: "success",
};

const securityReady = {
  data: {
    passkeys: [],
    passwordConfigured: true,
    recoveryCodes: { lastRegeneratedAt: now, remaining: 5 },
    totp: { enabled: true, enrolledAt: now },
  },
  requestId: "route-security-0001",
  state: "success",
};

const sessionsReady = {
  data: [],
  requestId: "route-sessions-0001",
  state: "success",
};

beforeEach(() => {
  vi.resetAllMocks();
  mocks.captureBillingInterruption.mockImplementation(async (operation) => operation());
  mocks.headers.mockResolvedValue(new Headers());
  mocks.notFound.mockImplementation(() => {
    throw new Error("not-found");
  });
  mocks.pathname.mockReturnValue("/account");
  mocks.readProfile.mockResolvedValue(profileSuccess);
  mocks.getAccountEntitlementOverview.mockResolvedValue(entitlementReady);
  mocks.getMaskedLicenceSummary.mockResolvedValue(licenceReady);
  mocks.getCurrentAccountDownload.mockResolvedValue(downloadReady);
  mocks.listLicenceDevices.mockResolvedValue(devicesReady);
  mocks.getBillingSummary.mockResolvedValue(billingSummaryReady);
  mocks.getBillingHistory.mockResolvedValue(billingHistoryReady);
  mocks.getPublicPricing.mockResolvedValue(pricingReady);
  mocks.readSecuritySummary.mockResolvedValue(securityReady);
  mocks.listSessions.mockResolvedValue(sessionsReady);
});

afterEach(() => cleanup());

function markup(node: ReactNode): string {
  return renderToStaticMarkup(node);
}

const profileAction: AccountFormAction = async () => ({
  data: { completed: true, refresh: "none" },
  requestId: "profile-action-0001",
  state: "success",
});

describe("account shell and universal skip target", () => {
  it("uses only shared W04 visual roles for the account ledger", () => {
    const ownedFiles = [
      "src/components/account/__tests__/account-routes-and-shell.test.tsx",
      "src/components/account/account-frame.tsx",
      "src/components/account/account-navigation.tsx",
      "src/components/account/account-shell.tsx",
      "src/components/account/account.module.css",
    ];
    const source = ownedFiles
      .map((file) => readFileSync(resolve(process.cwd(), file), "utf8"))
      .join("\n");
    const css = readFileSync(
      resolve(process.cwd(), "src/components/account/account.module.css"),
      "utf8",
    );
    const reservedSemantics = [["publication", "gate"].join("-"), ["gate", "amber"].join("-")];

    for (const reservedSemantic of reservedSemantics) {
      expect(source).not.toContain(reservedSemantic);
    }

    expect(css).not.toMatch(/#[\da-f]{3,8}\b|(?:rgb|hsl)a?\(/i);
    expect(css).not.toMatch(/scene-(?:bone|graphite)/);
    expect(css).not.toMatch(/(?:^|\n)\s*transform\s*:/);
    expect(css).toContain("var(--ipx-color-page");
    expect(css).toContain("var(--ipx-color-scene-near-black");
    expect(css).toContain("var(--ipx-color-dossier-elevated");
    expect(css).toContain("var(--ipx-color-active-surface");
    expect(css).toContain("var(--ipx-color-active-edge");
    expect(css).toContain("var(--ipx-radius-earned-card");
    expect(css).toContain("box-shadow: var(--ipx-shadow-earned-card);");

    const shadowValues = Array.from(css.matchAll(/box-shadow:\s*([^;]+);/g), (match) => match[1]);
    expect(shadowValues).toEqual(["var(--ipx-shadow-earned-card)", "none"]);
    for (const match of css.matchAll(/border(?:-[a-z-]+)?-radius:\s*([^;]+);/g)) {
      expect(match[1]).toMatch(/^var\(--ipx-radius-/);
    }
  });

  it("composes the root skip link and an organisation page with exactly one resolvable main", async () => {
    mocks.pathname.mockReturnValue("/account/organisation/billing");
    const account = await AccountLayout({
      children: <OrganisationAccountLoading />,
    });
    const html = markup(<RootLayout>{account}</RootLayout>);
    const documentResult = new DOMParser().parseFromString("<!doctype html>" + html, "text/html");
    const skipLink = documentResult.querySelector<HTMLAnchorElement>('a[href^="#"]');

    expect(skipLink?.textContent).toContain("Skip to content");
    expect(skipLink?.hash).toBe("#main-content");
    expect(documentResult.querySelectorAll("main")).toHaveLength(1);
    expect(documentResult.querySelector(skipLink?.hash ?? "#missing")).toBe(
      documentResult.querySelector("main"),
    );
    expect(documentResult.querySelector('[data-account-command-strip="true"]')?.tagName).toBe(
      "DIV",
    );
    expect(documentResult.querySelector('aside[aria-label="Account navigation"]')).toBe(null);
    expect(documentResult.querySelectorAll('nav[aria-label="Account sections"] a')).toHaveLength(8);
    expect(documentResult.querySelector('a[aria-current="page"]')?.textContent).toBe(
      "Organisation",
    );
  });

  it("renders an allowed account request", async () => {
    expect(markup(await AccountLayout({ children: <p>Protected child</p> }))).toContain(
      "Protected child",
    );
  });

  it.each([
    ["Next-Router-Prefetch", "1"],
    ["X-Middleware-Prefetch", "1"],
    ["Purpose", "prefetch"],
    ["Sec-Purpose", "prefetch"],
  ] as const)("rejects speculative %s requests", async (name, value) => {
    mocks.headers.mockResolvedValueOnce(new Headers({ [name]: value }));
    await expect(AccountLayout({ children: <p>Must not render</p> })).rejects.toThrow("not-found");
    expect(mocks.notFound).toHaveBeenCalledOnce();
  });

  it.each([
    ["/account", "Overview"],
    ["/account/security", "Security"],
    ["/account/security/passkeys", "Security"],
  ] as const)("marks account navigation for %s", async (path, label) => {
    mocks.pathname.mockReturnValue(path);
    const html = markup(await AccountLayout({ children: <p>Child</p> }));
    const documentResult = new DOMParser().parseFromString(html, "text/html");
    expect(documentResult.querySelector('a[aria-current="page"]')?.textContent).toBe(label);
  });
});

describe("real account route views", () => {
  it("renders the authenticated overview and stops before producer fan-out on expired profile", async () => {
    const readyOverview = markup(await AccountOverviewPage());
    expect(readyOverview).toContain("Synthetic Account");
    expect(readyOverview).toContain('data-account-dossier="true"');

    vi.clearAllMocks();
    mocks.readProfile.mockResolvedValue(profileExpired);
    expect(markup(await AccountOverviewPage())).toContain("Your secure session ended");
    expect(mocks.getAccountEntitlementOverview).not.toHaveBeenCalled();
    expect(mocks.getMaskedLicenceSummary).not.toHaveBeenCalled();
    expect(mocks.getCurrentAccountDownload).not.toHaveBeenCalled();
  });

  it("renders an entitlement interruption and a licensing interruption on overview", async () => {
    mocks.getAccountEntitlementOverview.mockResolvedValueOnce({
      failure: "fresh_auth_required",
      state: "interrupted",
    });
    expect(markup(await AccountOverviewPage())).toContain("Confirm your identity");

    mocks.getMaskedLicenceSummary.mockResolvedValueOnce(licenceExpired);
    expect(markup(await AccountOverviewPage())).toContain("Your secure session ended");
  });

  it("collapses unavailable billing and licensing composition into reviewed degraded states", async () => {
    mocks.getAccountEntitlementOverview.mockRejectedValueOnce(new Error("private billing setup"));
    mocks.getMaskedLicenceSummary.mockRejectedValueOnce(new Error("private licensing setup"));
    expect(markup(await AccountOverviewPage())).toContain("Entitlement is temporarily unavailable");

    mocks.getMaskedLicenceSummary.mockRejectedValueOnce(new Error("private licensing setup"));
    expect(markup(await AccountLicencePage())).toContain("Temporarily unavailable");

    mocks.getBillingSummary.mockRejectedValueOnce(new Error("private billing setup"));
    mocks.getBillingHistory.mockRejectedValueOnce(new Error("private billing setup"));
    mocks.getAccountEntitlementOverview.mockRejectedValueOnce(new Error("private billing setup"));
    mocks.getPublicPricing.mockRejectedValueOnce(new Error("private pricing setup"));
    expect(markup(await AccountBillingPage())).toContain("Billing is temporarily unavailable");
  });

  it("renders ready and expired profile routes with the actual profile view", async () => {
    expect(markup(await AccountProfilePage())).toContain("Save profile");
    mocks.readProfile.mockResolvedValueOnce(profileExpired);
    expect(markup(await AccountProfilePage())).toContain("Sign in again");
  });

  it("renders ready and access licence routes", async () => {
    const ready = markup(await AccountLicencePage());
    expect(ready).toContain("MASK-••••-TAIL");
    expect(ready).toContain("Reveal full key");

    mocks.getMaskedLicenceSummary.mockResolvedValueOnce(licenceExpired);
    expect(markup(await AccountLicencePage())).toContain("Your secure session ended");
  });

  it("renders ready and access device routes", async () => {
    expect(markup(await AccountDevicesPage())).toContain("Studio Mac");
    mocks.listLicenceDevices.mockResolvedValueOnce(licenceExpired);
    expect(markup(await AccountDevicesPage())).toContain("Your secure session ended");
  });

  it("renders available and access-controlled download routes", async () => {
    expect(markup(await AccountDownloadsPage())).toContain("Download IPXEase");
    mocks.getCurrentAccountDownload.mockResolvedValueOnce({
      canRequestDownload: false,
      reason: "access-denied",
      state: "ineligible",
    });
    expect(markup(await AccountDownloadsPage())).toContain("This account action is not available");
  });

  it("gates billing on profile before fan-out and renders the ready route", async () => {
    expect(markup(await AccountBillingPage())).toContain("Synthetic Pro");

    vi.clearAllMocks();
    mocks.readProfile.mockResolvedValue(profileExpired);
    expect(markup(await AccountBillingPage())).toContain("Your secure session ended");
    expect(mocks.getBillingSummary).not.toHaveBeenCalled();
    expect(mocks.getBillingHistory).not.toHaveBeenCalled();
  });

  it.each([
    ["summary", "fresh_auth_required", "Confirm your identity"],
    ["history", "session_expired", "Your secure session ended"],
    ["entitlement", "forbidden", "This account action is not available"],
  ] as const)("renders a typed %s billing interruption", async (source, failure, expected) => {
    if (source === "summary") {
      mocks.getBillingSummary.mockResolvedValue({
        failure,
        state: "interrupted",
      });
    } else if (source === "history") {
      mocks.getBillingHistory.mockResolvedValue({
        failure,
        state: "interrupted",
      });
    } else {
      mocks.getAccountEntitlementOverview.mockResolvedValue({
        failure,
        state: "interrupted",
      });
    }
    expect(markup(await AccountBillingPage())).toContain(expected);
  });

  it("renders ready and access security routes", async () => {
    expect(markup(await AccountSecurityPage())).toContain("Recovery codes");
    mocks.listSessions.mockResolvedValueOnce(profileExpired);
    expect(markup(await AccountSecurityPage())).toContain("Your secure session ended");
  });

  it("renders loading and safe errors without exposing exception text", () => {
    expect(markup(<AccountLoading />)).toContain("Loading secure account data");

    const reset = vi.fn<() => void>();
    const { rerender } = render(
      <AccountError error={new Error("private vendor failure")} reset={reset} />,
    );
    expect(screen.getByText("Unavailable")).toBeTruthy();
    expect(screen.queryByText("private vendor failure")).toBeNull();
    fireEvent.click(screen.getByRole("button", { name: "Retry account request" }));
    expect(reset).toHaveBeenCalledOnce();

    const safe = new Error("private");
    Object.defineProperty(safe, "digest", { value: "safe-digest-0001" });
    rerender(<AccountError error={safe} reset={reset} />);
    expect(screen.getByText("safe-digest-0001")).toBeTruthy();
  });
});

describe("profile availability wrappers", () => {
  it("disables profile and email mutation surfaces when live data is degraded", () => {
    const degraded = {
      availability: "degraded",
      displayName: "Unavailable",
      emailVerified: false,
      locale: null,
      maskedEmail: "Unavailable",
      problem: {
        detail: "Live profile unavailable.",
        requestId: "profile-degraded-0001",
        retryable: true,
        title: "Profile unavailable",
      },
      productUpdatesEnabled: false,
      securityNoticesRequired: true,
    } satisfies AccountProfileViewModel;
    const html = markup(
      <AccountProfile
        beginEmailChangeAction={profileAction}
        profile={degraded}
        updateProfileAction={profileAction}
      />,
    );
    expect(html).toContain("Profile changes are paused");
    const documentResult = new DOMParser().parseFromString(html, "text/html");
    const verificationTerm = Array.from(documentResult.querySelectorAll("dt")).find(
      (term) => term.textContent === "Verification",
    );
    expect(verificationTerm?.nextElementSibling?.textContent).toBe("Unavailable");
    expect(html).toContain("disabled");
  });

  it("states unverified email without implying verification", () => {
    const model = {
      ...degradedProfileBase,
      availability: "ready",
      emailVerified: false,
    } satisfies AccountProfileViewModel;
    expect(
      markup(
        <AccountProfile
          beginEmailChangeAction={profileAction}
          profile={model}
          updateProfileAction={profileAction}
        />,
      ),
    ).toContain("Verification required");
  });
});

const degradedProfileBase = {
  availability: "degraded",
  displayName: "Synthetic Account",
  emailVerified: false,
  locale: "en-GB",
  maskedEmail: "s••••••••@example.invalid",
  problem: null,
  productUpdatesEnabled: false,
  securityNoticesRequired: true,
} satisfies AccountProfileViewModel;
