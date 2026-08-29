import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

const mocks = vi.hoisted(() => ({
  changePassword: vi.fn<(...args: unknown[]) => Promise<unknown>>(),
  deletePasskey: vi.fn<(...args: unknown[]) => Promise<unknown>>(),
  disableTotp: vi.fn<(...args: unknown[]) => Promise<unknown>>(),
  redirect: vi.fn<(path: string) => never>(),
  requestEmailChange: vi.fn<(...args: unknown[]) => Promise<unknown>>(),
  revalidatePath: vi.fn<(path: string) => void>(),
  revokeOtherSessions: vi.fn<(...args: unknown[]) => Promise<unknown>>(),
  revokeSession: vi.fn<(...args: unknown[]) => Promise<unknown>>(),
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

import { changeAccountPasswordAction, revokeAccountSessionAction } from "../server/auth-actions";

beforeEach(() => {
  mocks.redirect.mockImplementation((path: string) => {
    throw new Error(`redirect:${path}`);
  });
});

afterEach(() => {
  vi.clearAllMocks();
});

describe("account authentication action navigation", () => {
  it("executes W13's reviewed post-password-change sign-in navigation", async () => {
    mocks.changePassword.mockResolvedValue({
      data: {
        completed: true,
        navigation: { kind: "internal", path: "/login" },
      },
      requestId: "synthetic-password-change",
      state: "success",
    });

    await expect(changeAccountPasswordAction(null, new FormData())).rejects.toThrow(
      "redirect:/login",
    );
    expect(mocks.redirect).toHaveBeenCalledWith("/login");
  });

  it("signs in again if a tampered request revokes the current session", async () => {
    mocks.revokeSession.mockResolvedValue({
      data: {
        currentSessionEnded: true,
        revokedSessionId: "opaque-current-session",
      },
      requestId: "synthetic-session-revocation",
      state: "success",
    });

    await expect(revokeAccountSessionAction(null, new FormData())).rejects.toThrow(
      "redirect:/login",
    );
    expect(mocks.redirect).toHaveBeenCalledWith("/login");
  });
});
