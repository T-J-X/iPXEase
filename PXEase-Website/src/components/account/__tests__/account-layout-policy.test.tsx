import type { ReactNode } from "react";

import { describe, expect, it, vi } from "vitest";

const mocks = vi.hoisted(() => ({
  headers: vi.fn<() => Promise<Headers>>(),
  notFound: vi.fn<() => never>(),
}));

vi.mock("next/headers", () => ({ headers: mocks.headers }));
vi.mock("next/navigation", () => ({ notFound: mocks.notFound }));
vi.mock("../account-shell", () => ({
  AccountShell: ({ children }: { children: ReactNode }) => children,
}));

import AccountLayout from "../../../app/account/layout";

describe("account request policy", () => {
  it("stops a speculative router prefetch before rendering children", async () => {
    mocks.headers.mockResolvedValue(new Headers({ "Next-Router-Prefetch": "1" }));
    mocks.notFound.mockImplementation(() => {
      throw new Error("prefetch-stopped");
    });

    await expect(AccountLayout({ children: <p>principal-scoped-content</p> })).rejects.toThrow(
      "prefetch-stopped",
    );
    expect(mocks.notFound).toHaveBeenCalledOnce();
  });
});
