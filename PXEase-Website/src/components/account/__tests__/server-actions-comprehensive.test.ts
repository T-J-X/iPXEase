import { beforeEach, describe, expect, it, vi } from "vitest";

import { createSafeProblem, type SafeProblemCode } from "@/lib/security/safe-problem";

const mocks = vi.hoisted(() => ({
  changePassword: vi.fn<(...args: unknown[]) => Promise<unknown>>(),
  deactivateLicenceDevice: vi.fn<(...args: unknown[]) => Promise<unknown>>(),
  deletePasskey: vi.fn<(...args: unknown[]) => Promise<unknown>>(),
  disableTotp: vi.fn<(...args: unknown[]) => Promise<unknown>>(),
  issueAccountDownload: vi.fn<(...args: unknown[]) => Promise<unknown>>(),
  redirect: vi.fn<(path: string) => never>(),
  requestEmailChange: vi.fn<(...args: unknown[]) => Promise<unknown>>(),
  revalidatePath: vi.fn<(path: string) => void>(),
  revokeOtherSessions: vi.fn<(...args: unknown[]) => Promise<unknown>>(),
  revokeSession: vi.fn<(...args: unknown[]) => Promise<unknown>>(),
  rotateLicenceKey: vi.fn<(...args: unknown[]) => Promise<unknown>>(),
  updateProfile: vi.fn<(...args: unknown[]) => Promise<unknown>>(),
}));

vi.mock("server-only", () => ({}));
vi.mock("next/cache", () => ({ revalidatePath: mocks.revalidatePath }));
vi.mock("next/navigation", () => ({ redirect: mocks.redirect }));
vi.mock("@/features/auth/public/profile", () => ({
  requestEmailChange: mocks.requestEmailChange,
  updateProfile: mocks.updateProfile,
}));
vi.mock("@/features/auth/public/security", () => ({
  changePassword: mocks.changePassword,
  deletePasskey: mocks.deletePasskey,
  disableTotp: mocks.disableTotp,
}));
vi.mock("@/features/auth/public/sessions", () => ({
  revokeOtherSessions: mocks.revokeOtherSessions,
  revokeSession: mocks.revokeSession,
}));
vi.mock("@/features/licensing/public/deactivate-licence-device", () => ({
  deactivateLicenceDevice: mocks.deactivateLicenceDevice,
}));
vi.mock("@/features/licensing/public/rotate-licence-key", () => ({
  rotateLicenceKey: mocks.rotateLicenceKey,
}));
vi.mock("@/features/releases/public/account-download-actions", () => ({
  issueAccountDownload: mocks.issueAccountDownload,
}));

import {
  changeAccountPasswordAction,
  deleteAccountPasskeyAction,
  disableAccountTotpAction,
  requestAccountEmailChangeAction,
  revokeAccountSessionAction,
  revokeOtherAccountSessionsAction,
  updateAccountProfileAction,
} from "../server/auth-actions";
import { refreshAccountPaths } from "../server/account-revalidation";
import { issueAccountDownloadAction } from "../server/download-actions";
import {
  deactivateAccountDeviceAction,
  rotateAccountLicenceAction,
} from "../server/licensing-actions";

function problem(state: "mfa_required" | "rate_limited", code: SafeProblemCode) {
  const value = createSafeProblem(code, "action-problem-0001");
  return { problem: value, requestId: value.requestId, state };
}

function form(values: Readonly<Record<string, string | Blob>>): FormData {
  const data = new FormData();
  for (const [name, value] of Object.entries(values)) {
    data.set(name, value);
  }
  return data;
}

beforeEach(() => {
  vi.resetAllMocks();
  mocks.redirect.mockImplementation((path) => {
    throw new Error("redirect:" + path);
  });
});

describe("account authentication server actions", () => {
  it("completes profile and email changes while revalidating only affected reads", async () => {
    mocks.updateProfile.mockResolvedValue({
      data: { ignored: "producer DTO is not reflected" },
      requestId: "profile-update-0001",
      state: "success",
    });
    mocks.requestEmailChange.mockResolvedValue({
      data: { ignored: "protected handoff" },
      requestId: "email-change-0001",
      state: "success",
    });

    await expect(updateAccountProfileAction(null, new FormData())).resolves.toEqual({
      data: { completed: true, refresh: "required" },
      requestId: "profile-update-0001",
      state: "success",
    });
    await expect(requestAccountEmailChangeAction(null, new FormData())).resolves.toEqual({
      data: { completed: true, refresh: "none" },
      requestId: "email-change-0001",
      state: "success",
    });
    expect(mocks.revalidatePath.mock.calls.map(([path]) => path)).toEqual([
      "/account/profile",
      "/account",
    ]);
  });

  it("passes through typed producer failures and contains thrown failures", async () => {
    const typed = problem("mfa_required", "mfa_required");
    mocks.updateProfile.mockResolvedValue(typed);
    mocks.requestEmailChange.mockRejectedValue(new Error("private producer detail"));

    await expect(updateAccountProfileAction(null, new FormData())).resolves.toEqual(typed);
    await expect(requestAccountEmailChangeAction(null, new FormData())).resolves.toMatchObject({
      problem: { code: "internal_error" },
      state: "error",
    });
    expect(mocks.revalidatePath).not.toHaveBeenCalled();
  });

  it("uses W13's reviewed password navigation and fails unexpected paths to sign-in", async () => {
    mocks.changePassword
      .mockResolvedValueOnce({
        data: { completed: true, navigation: { kind: "internal", path: "/login" } },
        requestId: "password-change-0001",
        state: "success",
      })
      .mockResolvedValueOnce({
        data: { completed: true, navigation: { kind: "internal", path: "/unexpected" } },
        requestId: "password-change-0002",
        state: "success",
      });
    const attempts = [
      changeAccountPasswordAction(null, new FormData()),
      changeAccountPasswordAction(null, new FormData()),
    ];
    await Promise.all(
      attempts.map((attempt) => expect(attempt).rejects.toThrow("redirect:/login")),
    );
    expect(mocks.revalidatePath).toHaveBeenCalledTimes(4);
  });

  it("passes through password step-up and contains producer exceptions", async () => {
    const typed = problem("mfa_required", "mfa_required");
    mocks.changePassword.mockResolvedValueOnce(typed).mockRejectedValueOnce(new Error("private"));

    await expect(changeAccountPasswordAction(null, new FormData())).resolves.toEqual(typed);
    await expect(changeAccountPasswordAction(null, new FormData())).resolves.toMatchObject({
      problem: { code: "internal_error" },
      state: "error",
    });
  });

  it("completes passkey and TOTP actions even when UI invalidation fails", async () => {
    mocks.deletePasskey.mockResolvedValue({
      data: { deletedPasskeyId: "opaque-passkey" },
      requestId: "passkey-delete-0001",
      state: "success",
    });
    mocks.disableTotp.mockResolvedValue({
      data: { completed: true },
      requestId: "totp-disable-0001",
      state: "success",
    });
    mocks.revalidatePath.mockImplementationOnce(() => {
      throw new Error("invalidation failed");
    });

    await expect(deleteAccountPasskeyAction(null, new FormData())).resolves.toMatchObject({
      data: { completed: true, refresh: "required" },
      state: "success",
    });
    await expect(disableAccountTotpAction(null, new FormData())).resolves.toMatchObject({
      data: { completed: true, refresh: "required" },
      state: "success",
    });
  });

  it("redirects after current-session revocation and completes other revocations", async () => {
    mocks.revokeSession
      .mockResolvedValueOnce({
        data: { currentSessionEnded: true, revokedSessionId: "opaque-current" },
        requestId: "session-revoke-0001",
        state: "success",
      })
      .mockResolvedValueOnce({
        data: { currentSessionEnded: false, revokedSessionId: "opaque-other" },
        requestId: "session-revoke-0002",
        state: "success",
      });

    await expect(revokeAccountSessionAction(null, new FormData())).rejects.toThrow(
      "redirect:/login",
    );
    await expect(revokeAccountSessionAction(null, new FormData())).resolves.toMatchObject({
      data: { completed: true, refresh: "required" },
      state: "success",
    });
  });

  it("passes through failed revocation and contains exceptions from both session operations", async () => {
    const typed = problem("rate_limited", "rate_limited");
    mocks.revokeSession
      .mockResolvedValueOnce(typed)
      .mockRejectedValueOnce(new Error("private session error"));
    mocks.revokeOtherSessions
      .mockResolvedValueOnce({
        data: { revokedCount: 2 },
        requestId: "other-sessions-0001",
        state: "success",
      })
      .mockRejectedValueOnce(new Error("private session error"));

    await expect(revokeAccountSessionAction(null, new FormData())).resolves.toEqual(typed);
    await expect(revokeAccountSessionAction(null, new FormData())).resolves.toMatchObject({
      problem: { code: "internal_error" },
      state: "error",
    });
    await expect(revokeOtherAccountSessionsAction(null, new FormData())).resolves.toMatchObject({
      data: { completed: true, refresh: "required" },
      state: "success",
    });
    await expect(revokeOtherAccountSessionsAction(null, new FormData())).resolves.toMatchObject({
      problem: { code: "internal_error" },
      state: "error",
    });
  });

  it("attempts every requested revalidation path after an individual failure", () => {
    mocks.revalidatePath.mockImplementationOnce(() => {
      throw new Error("first path failed");
    });
    refreshAccountPaths(["/account/security", "/account"]);
    expect(mocks.revalidatePath.mock.calls.map(([path]) => path)).toEqual([
      "/account/security",
      "/account",
    ]);
  });
});

describe("licensing server actions", () => {
  it.each([
    new FormData(),
    form({ requestKey: "" }),
    form({ requestKey: "x".repeat(201) }),
    form({ requestKey: "line\nbreak" }),
    form({ requestKey: new Blob(["not text"]) }),
  ])("rejects malformed rotation request keys before W17", async (data) => {
    await expect(rotateAccountLicenceAction(null, data)).resolves.toMatchObject({
      problem: { code: "invalid_request" },
      state: "error",
    });
  });

  it("completes rotation, passes typed denial and contains W17 exceptions", async () => {
    mocks.rotateLicenceKey
      .mockResolvedValueOnce({
        data: { outcome: "rotated" },
        requestId: "licence-rotate-0001",
        state: "success",
      })
      .mockResolvedValueOnce(problem("mfa_required", "mfa_required"))
      .mockRejectedValueOnce(new Error("private W17 detail"));
    const data = form({ requestKey: "opaque-request-key" });

    await expect(rotateAccountLicenceAction(null, data)).resolves.toMatchObject({
      data: { completed: true, refresh: "required" },
      state: "success",
    });
    await expect(rotateAccountLicenceAction(null, data)).resolves.toMatchObject({
      state: "mfa_required",
    });
    await expect(rotateAccountLicenceAction(null, data)).resolves.toMatchObject({
      problem: { code: "internal_error" },
      state: "error",
    });
    expect(mocks.rotateLicenceKey).toHaveBeenCalledWith({
      requestKey: "opaque-request-key",
    });
  });

  it.each([
    form({ requestKey: "opaque-request-key" }),
    form({ deviceId: "opaque-device" }),
    form({ deviceId: "", requestKey: "opaque-request-key" }),
    form({ deviceId: "opaque-device", requestKey: "bad\u0000key" }),
  ])("rejects incomplete or malformed deactivation authority", async (data) => {
    await expect(deactivateAccountDeviceAction(null, data)).resolves.toMatchObject({
      problem: { code: "invalid_request" },
      state: "error",
    });
  });

  it("completes deactivation, passes typed denial and contains W17 exceptions", async () => {
    mocks.deactivateLicenceDevice
      .mockResolvedValueOnce({
        data: { deviceId: "opaque-device", outcome: "deactivated" },
        requestId: "device-deactivate-0001",
        state: "success",
      })
      .mockResolvedValueOnce(problem("rate_limited", "rate_limited"))
      .mockRejectedValueOnce(new Error("private W17 detail"));
    const data = form({
      deviceId: "opaque-device",
      requestKey: "opaque-request-key",
    });

    await expect(deactivateAccountDeviceAction(null, data)).resolves.toMatchObject({
      data: { completed: true, refresh: "required" },
      state: "success",
    });
    await expect(deactivateAccountDeviceAction(null, data)).resolves.toMatchObject({
      state: "rate_limited",
    });
    await expect(deactivateAccountDeviceAction(null, data)).resolves.toMatchObject({
      problem: { code: "internal_error" },
      state: "error",
    });
    expect(mocks.deactivateLicenceDevice).toHaveBeenCalledWith({
      deviceId: "opaque-device",
      requestKey: "opaque-request-key",
    });
  });
});

describe("download issuance server action", () => {
  it.each([
    new FormData(),
    form({ releaseId: "" }),
    form({ releaseId: "x".repeat(201) }),
    form({ releaseId: "bad\rvalue" }),
    form({ releaseId: new Blob(["not text"]) }),
  ])("rejects malformed opaque release identifiers", async (data) => {
    await expect(issueAccountDownloadAction(null, data)).resolves.toMatchObject({
      problem: { code: "invalid_request" },
      state: "error",
    });
    expect(mocks.issueAccountDownload).not.toHaveBeenCalled();
  });

  it("redirects only to W18's credential-free artifact path", async () => {
    mocks.issueAccountDownload.mockResolvedValue({
      expiresAt: "2030-01-15T10:35:00.000Z",
      href: "/api/releases/artifacts/opaque-release",
      release: {},
      state: "issued",
    });
    await expect(
      issueAccountDownloadAction(null, form({ releaseId: "opaque-release" })),
    ).rejects.toThrow("redirect:/api/releases/artifacts/opaque-release");
  });

  it("fails closed on an invalid issued href", async () => {
    mocks.issueAccountDownload.mockResolvedValue({
      expiresAt: "2030-01-15T10:35:00.000Z",
      href: "https://attacker.invalid/artifact",
      release: {},
      state: "issued",
    });
    await expect(
      issueAccountDownloadAction(null, form({ releaseId: "opaque-release" })),
    ).resolves.toMatchObject({
      problem: { code: "internal_error" },
      state: "error",
    });
  });

  it.each([
    [{ state: "paused" }, "conflict"],
    [{ state: "recalled" }, "conflict"],
    [{ state: "no-compatible" }, "conflict"],
    [{ state: "degraded" }, "temporarily_unavailable"],
    [{ reason: "authentication-required", state: "ineligible" }, "authentication_required"],
    [{ reason: "access-denied", state: "ineligible" }, "resource_unavailable"],
    [{ reason: "expired", state: "ineligible" }, "resource_unavailable"],
    [{ reason: "no-entitlement", state: "ineligible" }, "resource_unavailable"],
    [{ reason: "revoked", state: "ineligible" }, "resource_unavailable"],
  ] as const)("maps W18 outcome %# to %s", async (outcome, code) => {
    mocks.issueAccountDownload.mockResolvedValue(outcome);
    await expect(
      issueAccountDownloadAction(null, form({ releaseId: "opaque-release" })),
    ).resolves.toMatchObject({ problem: { code } });
    expect(mocks.revalidatePath).toHaveBeenCalledWith("/account/downloads");
    expect(mocks.revalidatePath).toHaveBeenCalledWith("/account");
  });

  it("contains thrown issuance failures without revalidating an unknown outcome", async () => {
    mocks.issueAccountDownload.mockRejectedValue(new Error("private release detail"));
    await expect(
      issueAccountDownloadAction(null, form({ releaseId: "opaque-release" })),
    ).resolves.toMatchObject({
      problem: { code: "internal_error" },
      state: "error",
    });
    expect(mocks.revalidatePath).not.toHaveBeenCalled();
  });
});
