import { render, screen } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";

import type { OrganisationFormActionState } from "../public/types";

const formMocks = vi.hoisted(() => ({
  action: vi.fn<(formData: FormData) => void>(),
  pending: false,
  serverAction: vi.fn<() => Promise<void>>(),
  state: { status: "idle", message: "" } as OrganisationFormActionState,
}));

vi.mock("react", async (importOriginal) => {
  const actual = await importOriginal<typeof import("react")>();
  return {
    ...actual,
    useActionState: () => [formMocks.state, formMocks.action, formMocks.pending] as const,
  };
});

vi.mock("../server/actions", () => ({
  acceptOrganisationInvitationAction: formMocks.serverAction,
  changeOrganisationMemberRoleAction: formMocks.serverAction,
  createOrganisationAction: formMocks.serverAction,
  inviteOrganisationMemberAction: formMocks.serverAction,
  openOrganisationBillingPortalAction: formMocks.serverAction,
  openOrganisationInvoiceAction: formMocks.serverAction,
  removeOrganisationMemberAction: formMocks.serverAction,
  resendOrganisationInvitationAction: formMocks.serverAction,
  revokeOrganisationInvitationAction: formMocks.serverAction,
  selectOrganisationAction: formMocks.serverAction,
  transferOrganisationOwnershipAction: formMocks.serverAction,
  updateOrganisationAction: formMocks.serverAction,
}));

import {
  AcceptInvitationForm,
  CreateOrganisationForm,
  InvitationControls,
  InviteMemberForm,
  MemberRemovalForm,
  MemberRoleForm,
  OrganisationSelector,
  OwnershipTransferForm,
  UpdateOrganisationForm,
} from "../ui/OrganisationForms";
import {
  OrganisationBillingPortalForm,
  OrganisationInvoiceHandoffForm,
} from "../ui/OrganisationBillingActions";

beforeEach(() => {
  formMocks.pending = false;
  formMocks.state = { status: "idle", message: "" };
});

describe("organisation form states", () => {
  it("renders field errors and an assertive support reference", () => {
    formMocks.state = {
      status: "error",
      message: "Review the highlighted fields.",
      requestId: "request_form_error",
      fieldErrors: {
        name: ["Enter a valid name."],
        slug: ["Enter a valid slug."],
        email: ["Enter a valid email."],
        role: ["Choose a role."],
      },
    };

    render(
      <>
        <CreateOrganisationForm idempotencyKey="idempotency-create" />
        <UpdateOrganisationForm
          name="Alpha Research"
          expectedAggregateVersion="7"
          idempotencyKey="idempotency-update"
        />
        <InviteMemberForm idempotencyKey="idempotency-invite" />
      </>,
    );

    expect(screen.getAllByRole("alert")).toHaveLength(3);
    expect(screen.getAllByText("request_form_error")).toHaveLength(3);
    expect(screen.getAllByText("Enter a valid name.")).toHaveLength(2);
    expect(screen.getByText("Enter a valid slug.")).toBeVisible();
    expect(screen.getByText("Enter a valid email.")).toBeVisible();
    expect(screen.getByText("Choose a role.")).toBeVisible();
    for (const input of screen.getAllByRole("textbox")) {
      expect(input).toHaveAttribute("aria-invalid", "true");
    }
  });

  it("renders polite success feedback with and without a support reference", () => {
    formMocks.state = {
      status: "success",
      message: "Organisation saved.",
      requestId: "request_form_success",
    };
    const view = render(
      <UpdateOrganisationForm
        name="Alpha Research"
        expectedAggregateVersion="7"
        idempotencyKey="idempotency-update"
      />,
    );
    expect(screen.getByText("Organisation saved.").closest("output")).toBeInTheDocument();
    expect(screen.getByText("request_form_success")).toBeVisible();

    view.unmount();
    formMocks.state = { status: "success", message: "Organisation saved." };
    render(
      <UpdateOrganisationForm
        name="Alpha Research"
        expectedAggregateVersion="7"
        idempotencyKey="idempotency-update"
      />,
    );
    expect(screen.queryByText(/Support reference:/)).not.toBeInTheDocument();
  });

  it("renders an assertive form error without requiring a support reference", () => {
    formMocks.state = {
      status: "error",
      message: "The organisation action was denied.",
    };
    render(<InviteMemberForm idempotencyKey="idempotency-invite" />);
    expect(screen.getByRole("alert")).toHaveTextContent("The organisation action was denied.");
    expect(screen.queryByText(/Support reference:/)).not.toBeInTheDocument();
  });

  it("disables every pending command and exposes progress text", () => {
    formMocks.pending = true;
    render(
      <>
        <OrganisationSelector organisations={[]} />
        <CreateOrganisationForm idempotencyKey="idempotency-create" />
        <InviteMemberForm idempotencyKey="idempotency-invite" />
        <InvitationControls
          invitationRef="invitation-reference"
          resendIdempotencyKey="idempotency-resend"
          revokeIdempotencyKey="idempotency-revoke"
        />
        <MemberRoleForm
          memberId="member-ref"
          currentRole="member"
          expectedAggregateVersion="7"
          expectedConsequenceRevision="7"
        />
        <MemberRemovalForm
          memberId="member-ref"
          memberName="Member"
          expectedAggregateVersion="7"
          expectedConsequenceRevision="7"
          consequence="release_assignments_and_queue_device_deactivations"
          assignedLicences={2}
          assignedDevices={3}
        />
        <OwnershipTransferForm
          members={[{ memberId: "member-ref", displayName: "Member" }]}
          expectedAggregateVersion="7"
          expectedConsequenceRevision="7"
        />
        <AcceptInvitationForm
          invitationRef="invitation-reference"
          idempotencyKey="idempotency-accept"
        />
        <OrganisationInvoiceHandoffForm reference="billing-reference" />
        <OrganisationBillingPortalForm />
      </>,
    );

    expect(screen.getAllByRole("button").every((button) => button.hasAttribute("disabled"))).toBe(
      true,
    );
    expect(screen.getAllByText("Saving…").length).toBeGreaterThan(0);
    expect(screen.getAllByText("Working…").length).toBeGreaterThan(0);
    expect(screen.getAllByText("Opening…")).toHaveLength(2);
    expect(screen.getByText(/2 assigned licences will be released/)).toHaveTextContent(
      "3 assigned Macs",
    );
  });

  it("renders conservative removal consequences for an unknown receipt value", () => {
    render(
      <MemberRemovalForm
        memberId="member-ref"
        memberName="Member"
        expectedAggregateVersion="7"
        expectedConsequenceRevision="7"
        consequence="unknown-consequence"
        assignedLicences={0}
        assignedDevices={0}
      />,
    );
    expect(screen.getByText("Organisation access and assignments will be removed.")).toBeVisible();
  });

  it("renders billing action failures with optional support correlation", () => {
    formMocks.state = {
      status: "error",
      message: "The billing handoff is unavailable.",
      requestId: "request_billing_action",
    };
    const view = render(<OrganisationInvoiceHandoffForm reference="billing-reference" />);
    expect(screen.getByRole("alert")).toHaveTextContent("request_billing_action");

    view.unmount();
    formMocks.state = {
      status: "error",
      message: "The billing handoff is unavailable.",
    };
    render(<OrganisationBillingPortalForm />);
    expect(screen.getByRole("alert")).not.toHaveTextContent("Support reference:");
  });
});
