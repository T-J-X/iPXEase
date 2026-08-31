import type {
  OrganisationAggregateVersion,
  OrganisationConsequenceRevision,
  OrganisationRole,
} from "@/contracts/organisations";
import type { OrganisationMemberLicensingImpact } from "@/contracts/licensing";
import type { PublicBillingHistoryItem } from "@/features/billing/public/get-billing-history";
import type { BillingSummary } from "@/features/billing/public/get-billing-summary";
import type { SafeProblem } from "@/lib/security/safe-problem";

/** Owner is only reachable through the dedicated fresh-MFA transfer command. */
export type AssignableOrganisationRole = "admin" | "billing" | "member";

export type OrganisationProblem = SafeProblem &
  Readonly<{
    retryable?: boolean;
    fieldErrors?: Readonly<Record<string, readonly string[]>>;
  }>;

export type OrganisationActionResult<T> =
  Readonly<{ ok: true; data: T }> | Readonly<{ ok: false; problem: OrganisationProblem }>;

export interface OrganisationOption {
  readonly id: string;
  readonly name: string;
  readonly slug: string;
  readonly active: boolean;
}

export type OrganisationMemberRemovalImpact = OrganisationMemberLicensingImpact;

export interface OrganisationMemberView {
  /** Present only when the viewer can perform a member mutation. */
  readonly memberRef?: string;
  readonly displayName: string;
  readonly email?: string;
  readonly role: OrganisationRole;
  readonly joinedAt: string;
  readonly isCurrentUser: boolean;
  readonly removalImpact?: OrganisationMemberRemovalImpact;
}

export interface OrganisationInvitationView {
  /**
   * An opaque, action-capable reference. It is only returned to principals who
   * can manage invitations and must be re-authorised on every use.
   */
  readonly actionRef?: string;
  readonly email: string;
  readonly role: AssignableOrganisationRole;
  readonly expiresAt: string;
}

export interface OrganisationCapabilities {
  readonly updateOrganisation: boolean;
  readonly inviteMembers: boolean;
  readonly viewInvitations: boolean;
  readonly removeMembers: boolean;
  readonly changeMemberRoles: boolean;
  readonly viewBilling: boolean;
  readonly manageBilling: boolean;
  readonly viewOrganisationLicence: boolean;
  readonly manageOrganisationDevices: boolean;
  readonly transferOwnership: boolean;
  readonly deleteOrganisation: false;
}

export interface OrganisationLimitsView {
  readonly memberLimit: number;
  readonly memberCount: number;
  readonly pendingInvitationCount?: number;
  readonly activeMacLimit: number;
  readonly activeMacCount: number;
}

export interface OrganisationReadyView {
  readonly state: "ready";
  readonly organisation: Readonly<{
    name: string;
    slug: string;
    aggregateVersion: OrganisationAggregateVersion;
    consequenceRevision: OrganisationConsequenceRevision;
  }>;
  readonly organisations: readonly OrganisationOption[];
  readonly capabilities: OrganisationCapabilities;
  readonly limits: OrganisationLimitsView;
  readonly members: readonly OrganisationMemberView[];
  readonly invitations: readonly OrganisationInvitationView[];
  readonly ownershipTransfer: Readonly<{
    enabled: boolean;
    unavailableReason?: string;
    eligibleMembers: readonly Readonly<{
      memberId: string;
      displayName: string;
      role: AssignableOrganisationRole;
    }>[];
  }>;
  readonly deletion: Readonly<{
    enabled: false;
    reason: string;
  }>;
  readonly links: Readonly<{
    billing?: "/account/organisation/billing";
    licence?: "/account/licence";
    devices?: "/account/devices";
  }>;
}

export type OrganisationAccountPageModel =
  | Readonly<{
      state: "unauthenticated";
      message: string;
    }>
  | Readonly<{
      state: "no-organisations";
      message: string;
      canCreate: boolean;
    }>
  | Readonly<{
      state: "selection-required";
      message: string;
      organisations: readonly OrganisationOption[];
    }>
  | Readonly<{
      state: "forbidden";
      message: string;
      organisations: readonly OrganisationOption[];
    }>
  | Readonly<{
      state: "degraded";
      message: string;
      retryable: boolean;
    }>
  | OrganisationReadyView;

interface OrganisationBillingProjectionView {
  readonly organisationName: string;
  readonly message: string;
  readonly summary: BillingSummary;
  readonly history:
    | Readonly<{
        state: "ready";
        items: readonly PublicBillingHistoryItem[];
        nextCursor: string | null;
      }>
    | Readonly<{
        state: "degraded";
        supportReference: string;
      }>;
}

export type OrganisationBillingPageModel =
  | Readonly<{
      state: "unauthenticated" | "forbidden";
      message: string;
    }>
  | Readonly<{
      state: "degraded";
      organisationName?: string;
      message: string;
      retryable: boolean;
    }>
  | Readonly<OrganisationBillingProjectionView & { state: "ready" }>
  | Readonly<
      OrganisationBillingProjectionView & {
        state: "manual-review";
        supportReference: string;
      }
    >;

export interface CreateOrganisationInput {
  readonly name: string;
  readonly slug: string;
  readonly idempotencyKey: string;
}

export interface SelectOrganisationInput {
  readonly organisationId: string;
}

export interface UpdateOrganisationInput {
  readonly name: string;
  readonly expectedAggregateVersion: string;
  readonly idempotencyKey: string;
}

export interface InviteOrganisationMemberInput {
  readonly email: string;
  readonly role: AssignableOrganisationRole;
  readonly idempotencyKey: string;
}

export interface InvitationActionInput {
  readonly invitationRef: string;
  readonly idempotencyKey: string;
}

export type AcceptOrganisationInvitationInput = InvitationActionInput;

export interface ChangeOrganisationMemberRoleInput {
  readonly memberId: string;
  readonly role: AssignableOrganisationRole;
  readonly expectedAggregateVersion: string;
  readonly expectedConsequenceRevision: string;
}

export interface RemoveOrganisationMemberInput {
  readonly memberId: string;
  readonly expectedAggregateVersion: string;
  readonly expectedConsequenceRevision: string;
}

export interface TransferOrganisationOwnershipInput {
  readonly targetMemberId: string;
  readonly expectedAggregateVersion: string;
  readonly expectedConsequenceRevision: string;
}

export interface OrganisationInvoiceHandoffInput {
  readonly reference: string;
}

export interface OrganisationBillingHandoffReceipt {
  readonly url: string;
  readonly expiresAt: string | null;
}

export interface OrganisationMutationReceipt {
  readonly outcome:
    | "created"
    | "selected"
    | "updated"
    | "invited"
    | "resent"
    | "revoked"
    | "accepted"
    | "role-changed"
    | "member-removed"
    | "ownership-transferred";
  readonly message: string;
}

export interface OrganisationFormActionState {
  readonly status: "idle" | "success" | "error";
  readonly message: string;
  readonly fieldErrors?: Readonly<Record<string, readonly string[]>>;
  readonly requestId?: string;
}

export const INITIAL_ORGANISATION_FORM_STATE: OrganisationFormActionState = {
  status: "idle",
  message: "",
};
