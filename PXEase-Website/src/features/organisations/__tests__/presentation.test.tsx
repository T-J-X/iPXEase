import { render, screen } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";
// cspell:words trialing

const presentationMocks = vi.hoisted(() => ({
  action: vi.fn<() => Promise<void>>(),
}));

vi.mock("../server/actions", () => ({
  acceptOrganisationInvitationAction: presentationMocks.action,
  changeOrganisationMemberRoleAction: presentationMocks.action,
  createOrganisationAction: presentationMocks.action,
  inviteOrganisationMemberAction: presentationMocks.action,
  openOrganisationBillingPortalAction: presentationMocks.action,
  openOrganisationInvoiceAction: presentationMocks.action,
  removeOrganisationMemberAction: presentationMocks.action,
  resendOrganisationInvitationAction: presentationMocks.action,
  revokeOrganisationInvitationAction: presentationMocks.action,
  selectOrganisationAction: presentationMocks.action,
  transferOrganisationOwnershipAction: presentationMocks.action,
  updateOrganisationAction: presentationMocks.action,
}));

import { createOrganisationService } from "../application/service";
import type { OrganisationBillingPageModel, OrganisationReadyView } from "../public/types";
import { InvitationAcceptanceView } from "../ui/InvitationAcceptanceView";
import { OrganisationAccountView } from "../ui/OrganisationAccountView";
import { OrganisationBillingView } from "../ui/OrganisationBillingView";
import {
  createSyntheticOrganisationHarness,
  SYNTHETIC_ACTORS,
} from "../__fixtures__/synthetic-organisations";

const REQUEST_ID = "request_w15_presentation";

async function accountModel(): Promise<OrganisationReadyView> {
  const harness = createSyntheticOrganisationHarness();
  const model = await createOrganisationService(harness.dependencies).getAccountPage(
    SYNTHETIC_ACTORS.alphaOwner,
    REQUEST_ID,
  );
  if (model.state !== "ready") throw new Error(`Expected ready account, received ${model.state}`);
  return model;
}

async function billingModel(): Promise<Extract<OrganisationBillingPageModel, { state: "ready" }>> {
  const harness = createSyntheticOrganisationHarness();
  const model = await createOrganisationService(harness.dependencies).getBillingPage(
    SYNTHETIC_ACTORS.alphaOwner,
    REQUEST_ID,
  );
  if (model.state !== "ready") throw new Error(`Expected ready billing, received ${model.state}`);
  return model;
}

describe("organisation account presentation", () => {
  it.each([
    {
      model: { state: "unauthenticated", message: "Sign in safely." } as const,
      heading: "Organisation",
      action: "Sign in",
    },
    {
      model: {
        state: "no-organisations",
        message: "Create your first organisation.",
        canCreate: true,
      } as const,
      heading: "Create an organisation",
      action: "Create organisation",
    },
    {
      model: {
        state: "no-organisations",
        message: "A Business plan is required.",
        canCreate: false,
      } as const,
      heading: "Create an organisation",
      action: "A Business entitlement is required",
    },
    {
      model: {
        state: "selection-required",
        message: "Choose a live membership.",
        organisations: [{ id: "org_alpha", name: "Alpha", slug: "alpha", active: false }],
      } as const,
      heading: "Choose an organisation",
      action: "Switch",
    },
    {
      model: {
        state: "forbidden",
        message: "The active organisation is unavailable.",
        organisations: [{ id: "org_beta", name: "Beta", slug: "beta", active: false }],
      } as const,
      heading: "Organisation unavailable",
      action: "Switch",
    },
    {
      model: {
        state: "forbidden",
        message: "No live membership remains.",
        organisations: [],
      } as const,
      heading: "Organisation unavailable",
      action: "No live membership remains.",
    },
    {
      model: {
        state: "degraded",
        message: "Live organisation data is unavailable.",
        retryable: true,
      } as const,
      heading: "Organisation temporarily unavailable",
      action: "Try again",
    },
  ])("renders $model.state without inferring authority", ({ model, heading, action }) => {
    const view = render(<OrganisationAccountView model={model} />);
    expect(screen.getByRole("heading", { level: 1, name: heading })).toBeInTheDocument();
    expect(screen.getAllByText(action, { exact: false }).length).toBeGreaterThan(0);
    view.unmount();
  });

  it("renders the complete owner view with private records and transactional consequences", async () => {
    const model = await accountModel();
    render(<OrganisationAccountView model={model} />);

    expect(screen.getByRole("heading", { level: 1, name: model.organisation.name })).toBeVisible();
    expect(screen.getAllByText("Pending invitations").length).toBeGreaterThan(0);
    expect(screen.getAllByText("Transfer ownership").length).toBeGreaterThan(0);
    expect(screen.getAllByText("Save role").length).toBeGreaterThan(0);
    expect(screen.getAllByText("Remove member").length).toBeGreaterThan(0);
    expect(screen.getByRole("link", { name: "Billing and invoices" })).toHaveAttribute(
      "href",
      "/account/organisation/billing",
    );
    expect(screen.getByRole("button", { name: "Delete organisation" })).toBeDisabled();
  });

  it("renders empty, invalid-date, singular-consequence, and disabled-transfer states", async () => {
    const ready = await accountModel();
    const member = ready.members.find((entry) => entry.role === "member");
    if (!member?.memberRef) throw new Error("Synthetic member is unavailable.");

    const model: OrganisationReadyView = {
      ...ready,
      limits: {
        memberLimit: ready.limits.memberLimit,
        memberCount: ready.limits.memberCount,
        activeMacLimit: ready.limits.activeMacLimit,
        activeMacCount: ready.limits.activeMacCount,
      },
      members: [
        {
          ...member,
          joinedAt: "not-a-date",
          removalImpact: {
            revision: "7",
            assignedLicences: 1,
            assignedDevices: 1,
            consequence: "release_assignments_and_queue_device_deactivations",
          },
        },
      ],
      invitations: [
        {
          email: "masked@example.test",
          role: "member",
          expiresAt: "not-a-date",
        },
      ],
      links: {},
      ownershipTransfer: {
        enabled: false,
        unavailableReason: "No eligible member is available.",
        eligibleMembers: [],
      },
    };

    render(<OrganisationAccountView model={model} />);
    expect(screen.getAllByText("Date unavailable").length).toBeGreaterThan(0);
    expect(screen.getByText(/1 assigned licence will be released/)).toHaveTextContent(
      "1 assigned Mac",
    );
    expect(
      screen.getByText("No additional organisation resources are assigned to your role."),
    ).toBeVisible();
    expect(screen.getByText("No eligible member is available.")).toBeVisible();
  });

  it("renders empty member and invitation collections", async () => {
    const ready = await accountModel();
    render(
      <OrganisationAccountView
        model={{
          ...ready,
          members: [],
          invitations: [],
          ownershipTransfer: {
            enabled: false,
            eligibleMembers: [],
          },
        }}
      />,
    );
    expect(screen.getByText("No member records are available.")).toBeVisible();
    expect(screen.getByText("There are no pending invitations.")).toBeVisible();
    expect(screen.getByText("There is no eligible member to receive ownership.")).toBeVisible();
  });

  it("omits private controls and records for a restricted member projection", async () => {
    const ready = await accountModel();
    const member = ready.members.find((entry) => entry.role === "member");
    if (!member) throw new Error("Synthetic member is unavailable.");

    render(
      <OrganisationAccountView
        model={{
          ...ready,
          capabilities: {
            ...ready.capabilities,
            updateOrganisation: false,
            inviteMembers: false,
            viewInvitations: false,
            removeMembers: false,
            changeMemberRoles: false,
            transferOwnership: false,
          },
          members: [
            {
              displayName: member.displayName,
              role: member.role,
              joinedAt: member.joinedAt,
              isCurrentUser: true,
            },
          ],
          invitations: [],
          links: {},
          ownershipTransfer: { enabled: false, eligibleMembers: [] },
        }}
      />,
    );

    expect(screen.getByText("You")).toBeVisible();
    expect(screen.queryByText("Organisation details")).not.toBeInTheDocument();
    expect(screen.queryByText("Invite a member")).not.toBeInTheDocument();
    expect(screen.queryByText("Pending invitations")).not.toBeInTheDocument();
    expect(screen.queryByText("Transfer ownership")).not.toBeInTheDocument();
    expect(screen.queryByText("Delete organisation")).not.toBeInTheDocument();
  });

  it("fails closed for a future unsupported account state", () => {
    expect(() =>
      render(
        Reflect.apply(OrganisationAccountView, undefined, [{ model: { state: "future-state" } }]),
      ),
    ).toThrow("Unsupported organisation account state.");
  });

  it("renders the purpose-bound invitation acceptance form without recipient detail", () => {
    render(
      <InvitationAcceptanceView invitationRef="abcdefghijklmnopqrstuvwxyzABCDEF0123456789._~-" />,
    );
    expect(screen.getByRole("heading", { name: "Join an organisation" })).toBeVisible();
    expect(screen.getByRole("button", { name: "Accept invitation" })).toBeEnabled();
    expect(screen.getByRole("link", { name: "Sign in first" })).toHaveAttribute("href", "/login");
  });
});

describe("organisation billing presentation", () => {
  it("renders the live Business projection, history, invoice, and portal actions", async () => {
    const model = await billingModel();
    render(<OrganisationBillingView model={model} />);
    expect(
      screen.getByRole("heading", {
        name: `${model.organisationName} billing`,
      }),
    ).toBeVisible();
    expect(screen.getAllByText("Business").length).toBeGreaterThan(0);
    expect(screen.getByText("Active")).toBeVisible();
    expect(screen.getByRole("button", { name: "Manage billing" })).toBeEnabled();
    expect(screen.getByRole("button", { name: "View invoice" })).toBeEnabled();
  });

  it.each(["none", "trialing", "past_due", "paused", "canceled"] as const)(
    "renders the %s subscription state without browser inference",
    async (subscriptionStatus) => {
      const ready = await billingModel();
      const view = render(
        <OrganisationBillingView
          model={{
            ...ready,
            summary: {
              ...ready.summary,
              plan: null,
              subscriptionStatus,
              recurringTotal: null,
              nextBilledAt: null,
              currentPeriodEndsAt: "not-a-date",
              cancellationEffectiveAt: "2027-01-02T00:00:00.000Z",
              capabilities: {
                ...ready.summary.capabilities,
                canOpenCustomerPortal: false,
              },
            },
            history: { state: "ready", items: [], nextCursor: null },
          }}
        />,
      );
      expect(screen.getByText("No active plan")).toBeVisible();
      expect(screen.getByText("Not scheduled")).toBeVisible();
      expect(screen.getAllByText("Not available").length).toBeGreaterThan(0);
      expect(screen.getByText("No billing records yet.")).toBeVisible();
      view.unmount();
    },
  );

  it("renders manual-review and degraded history support references", async () => {
    const ready = await billingModel();
    render(
      <OrganisationBillingView
        model={{
          ...ready,
          state: "manual-review",
          summary: { ...ready.summary, subscriptionStatus: "manual_review" },
          supportReference: "request_manual_review",
          history: {
            state: "degraded",
            supportReference: "request_history_degraded",
          },
        }}
      />,
    );
    expect(screen.getByText("Manual review required")).toBeVisible();
    expect(screen.getByText("request_manual_review")).toBeVisible();
    expect(screen.getByText("request_history_degraded")).toBeVisible();
  });

  it("omits absent manual-review and invoice references", async () => {
    const ready = await billingModel();
    render(
      <OrganisationBillingView
        model={{
          ...ready,
          state: "manual-review",
          summary: { ...ready.summary, subscriptionStatus: "manual_review" },
          supportReference: "",
          history: {
            state: "ready",
            nextCursor: null,
            items:
              ready.history.state === "ready"
                ? ready.history.items.map((item) => ({
                    ...item,
                    invoiceAvailable: false,
                  }))
                : [],
          },
        }}
      />,
    );
    expect(screen.getByText("Manual review required")).toBeVisible();
    expect(screen.queryByText("View invoice")).not.toBeInTheDocument();
  });

  it.each([
    {
      model: { state: "unauthenticated", message: "Sign in." } as const,
      link: "Sign in",
    },
    {
      model: {
        state: "forbidden",
        message: "Billing is unavailable.",
      } as const,
      link: "Back to organisation",
    },
    {
      model: {
        state: "degraded",
        message: "Retry later.",
        retryable: true,
      } as const,
      link: "Try again",
    },
    {
      model: {
        state: "degraded",
        organisationName: "Alpha",
        message: "Support is reviewing this projection.",
        retryable: false,
      } as const,
      link: "Back to organisation",
    },
  ])("renders the $model.state billing state", ({ model, link }) => {
    const view = render(<OrganisationBillingView model={model} />);
    expect(screen.getByRole("link", { name: link })).toBeVisible();
    view.unmount();
  });

  it("fails closed for a future unsupported subscription status", async () => {
    const ready = await billingModel();
    expect(() =>
      render(
        Reflect.apply(OrganisationBillingView, undefined, [
          {
            model: {
              ...ready,
              summary: { ...ready.summary, subscriptionStatus: "future-status" },
            },
          },
        ]),
      ),
    ).toThrow("Unsupported billing subscription status.");
  });
});
