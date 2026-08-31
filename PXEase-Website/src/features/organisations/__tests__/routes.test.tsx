import { fireEvent, render, screen } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";

import type { OrganisationQueries } from "../public/queries";

const mocks = vi.hoisted(() => ({
  getAccountPage: vi.fn<OrganisationQueries["getAccountPage"]>(),
  getBillingPage: vi.fn<OrganisationQueries["getBillingPage"]>(),
}));

vi.mock("../server/runtime", () => ({
  getOrganisationRuntime: () => ({
    queries: {
      getAccountPage: mocks.getAccountPage,
      getBillingPage: mocks.getBillingPage,
    },
  }),
}));
vi.mock("../ui/OrganisationAccountView", () => ({
  OrganisationAccountView: ({ model }: { model: { state: string } }) => (
    <div>account-model:{model.state}</div>
  ),
}));
vi.mock("../ui/OrganisationBillingView", () => ({
  OrganisationBillingView: ({ model }: { model: { state: string } }) => (
    <div>billing-model:{model.state}</div>
  ),
}));
vi.mock("../ui/InvitationAcceptanceView", () => ({
  InvitationAcceptanceView: ({ invitationRef }: { invitationRef: string }) => (
    <div>invitation-reference:{invitationRef || "empty"}</div>
  ),
}));

import OrganisationAccountError from "@/app/account/organisation/error";
import OrganisationAccountLoading from "@/app/account/organisation/loading";
import OrganisationAccountPage, {
  metadata as accountMetadata,
} from "@/app/account/organisation/page";
import OrganisationBillingLoading from "@/app/account/organisation/billing/loading";
import OrganisationBillingPage, {
  metadata as billingMetadata,
} from "@/app/account/organisation/billing/page";
import OrganisationInvitationPage, {
  metadata as invitationMetadata,
} from "@/app/account/organisation/invitations/accept/page";

beforeEach(() => {
  mocks.getAccountPage.mockReset();
  mocks.getBillingPage.mockReset();
  mocks.getAccountPage.mockResolvedValue({
    state: "degraded",
    message: "closed",
    retryable: true,
  });
  mocks.getBillingPage.mockResolvedValue({
    state: "forbidden",
    message: "closed",
  });
});

describe("organisation route entrypoints", () => {
  it("renders account and billing models returned by their server-only queries", async () => {
    const account = render(await OrganisationAccountPage());
    expect(screen.getByText("account-model:degraded")).toBeVisible();
    expect(mocks.getAccountPage).toHaveBeenCalledOnce();
    account.unmount();

    const billing = render(await OrganisationBillingPage());
    expect(screen.getByText("billing-model:forbidden")).toBeVisible();
    expect(mocks.getBillingPage).toHaveBeenCalledOnce();
    billing.unmount();

    expect(accountMetadata.robots).toMatchObject({
      index: false,
      follow: false,
    });
    expect(billingMetadata.robots).toMatchObject({
      index: false,
      follow: false,
    });
  });

  it.each([
    [{}, "empty"],
    [{ token: "short" }, "empty"],
    [{ token: ["abcdefghijklmnopqrstuvwxyzABCDEF0123456789"] }, "empty"],
    [{ token: "abcdefghijklmnopqrstuvwxyzABCDEF0123456789", extra: "value" }, "empty"],
    [{ token: "a".repeat(201) }, "empty"],
    [{ token: `${"a".repeat(31)}!` }, "empty"],
    [
      { token: "abcdefghijklmnopqrstuvwxyzABCDEF0123456789._~-" },
      "abcdefghijklmnopqrstuvwxyzABCDEF0123456789._~-",
    ],
  ] as const)(
    "binds invitation query input without treating it as a database ID",
    async (params, expected) => {
      const view = render(
        await OrganisationInvitationPage({
          searchParams: Promise.resolve(params),
        }),
      );
      expect(screen.getByText(`invitation-reference:${expected}`)).toBeVisible();
      view.unmount();
    },
  );

  it("keeps invitation metadata non-indexable and referrer-free", () => {
    expect(invitationMetadata).toMatchObject({
      robots: { index: false, follow: false },
      referrer: "no-referrer",
    });
  });

  it("renders both loading entrypoints as live, busy states", () => {
    const account = render(<OrganisationAccountLoading />);
    expect(screen.getByRole("heading", { name: "Loading organisation" })).toBeVisible();
    expect(screen.getByText("Loading current membership and permissions…")).toBeVisible();
    account.unmount();

    render(<OrganisationBillingLoading />);
    expect(screen.getByRole("heading", { name: "Loading billing access" })).toBeVisible();
    expect(screen.getByText("Checking current role and billing access…")).toBeVisible();
  });

  it("renders the closed error entrypoint and retries only on explicit activation", () => {
    const reset = vi.fn<() => void>();
    render(<OrganisationAccountError error={new Error("private detail")} reset={reset} />);
    expect(screen.queryByText("private detail")).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Try again" }));
    expect(reset).toHaveBeenCalledOnce();
  });
});
