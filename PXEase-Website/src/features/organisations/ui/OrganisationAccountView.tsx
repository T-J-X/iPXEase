import Link from "next/link";
import type { ReactNode } from "react";

import { AccountPageHeader } from "@/components/account/account-frame";
import {
  BoundaryBand,
  BoundaryBandDetail,
  BoundaryBandRow,
  BoundaryBandTerm,
} from "@/components/ui/editorial/BoundaryBand";

import type {
  OrganisationAccountPageModel,
  OrganisationMemberView,
  OrganisationReadyView,
} from "../public/types";
import {
  CreateOrganisationForm,
  InvitationControls,
  InviteMemberForm,
  MemberRemovalForm,
  MemberRoleForm,
  OrganisationSelector,
  OwnershipTransferForm,
  UpdateOrganisationForm,
} from "./OrganisationForms";
import { OrganisationAuthorityBand } from "./OrganisationAuthorityBand";
import styles from "./organisation-account.module.css";

const dateFormatter = new Intl.DateTimeFormat("en-GB", {
  dateStyle: "medium",
  timeZone: "Europe/London",
});

function idempotencyKey(): string {
  return crypto.randomUUID();
}

function unsupportedAccountState(value: never): never {
  void value;
  throw new Error("Unsupported organisation account state.");
}

function roleName(role: OrganisationMemberView["role"]): string {
  return role === "owner"
    ? "Owner"
    : role === "admin"
      ? "Admin"
      : role === "billing"
        ? "Billing"
        : "Member";
}

function formatDate(value: string): string {
  const date = new Date(value);
  return Number.isFinite(date.getTime()) ? dateFormatter.format(date) : "Date unavailable";
}

function MessageState({
  title,
  message,
  children,
}: {
  title: string;
  message: string;
  children?: ReactNode;
}) {
  return (
    <div className={styles.page}>
      <AccountPageHeader eyebrow="Account · Organisation" title={title} description={message} />
      {children ? (
        <div className={styles.authorityFlow}>
          <OrganisationAuthorityBand
            id="organisation-next-step"
            label="Next step"
            title="Continue securely"
          >
            {children}
          </OrganisationAuthorityBand>
        </div>
      ) : null}
    </div>
  );
}

function MemberRecord({
  member,
  model,
}: {
  member: OrganisationMemberView;
  model: OrganisationReadyView;
}) {
  const memberRef = member.memberRef;
  const assignableRole = member.role === "owner" ? null : member.role;
  const canMutateMember =
    assignableRole !== null && !member.isCurrentUser && memberRef !== undefined;
  const headingId = `member-${idempotencyKey()}-heading`;

  return (
    <li className={styles.recordCard}>
      <article className={styles.memberRecord} aria-labelledby={headingId}>
        <div className={styles.recordHeader}>
          <div>
            <h3 id={headingId} className={styles.recordTitle}>
              {member.displayName}
              {member.isCurrentUser ? <span className={styles.currentBadge}>You</span> : null}
            </h3>
            {member.email ? <p className={styles.privateValue}>{member.email}</p> : null}
          </div>
          <span className={styles.roleBadge}>{roleName(member.role)}</span>
        </div>
        <dl className={styles.definitionList}>
          <div>
            <dt>Joined</dt>
            <dd>{formatDate(member.joinedAt)}</dd>
          </div>
        </dl>
        {(model.capabilities.changeMemberRoles && canMutateMember) ||
        (model.capabilities.removeMembers && canMutateMember && member.removalImpact) ? (
          <details className={styles.progressiveDisclosure}>
            <summary aria-label={`Manage access for ${member.displayName}`}>Manage access</summary>
            <div className={styles.disclosureBody}>
              {model.capabilities.changeMemberRoles && canMutateMember ? (
                <MemberRoleForm
                  memberId={memberRef}
                  currentRole={assignableRole}
                  expectedAggregateVersion={model.organisation.aggregateVersion}
                  expectedConsequenceRevision={model.organisation.consequenceRevision}
                />
              ) : null}
              {model.capabilities.removeMembers && canMutateMember && member.removalImpact ? (
                <MemberRemovalForm
                  memberId={memberRef}
                  memberName={member.displayName}
                  expectedAggregateVersion={model.organisation.aggregateVersion}
                  expectedConsequenceRevision={member.removalImpact.revision}
                  consequence={member.removalImpact.consequence}
                  assignedLicences={member.removalImpact.assignedLicences}
                  assignedDevices={member.removalImpact.assignedDevices}
                />
              ) : null}
            </div>
          </details>
        ) : null}
      </article>
    </li>
  );
}

function ReadyAccount({ model }: { model: OrganisationReadyView }) {
  const currentMember = model.members.find((member) => member.isCurrentUser);
  const showsInvitations = model.capabilities.inviteMembers || model.capabilities.viewInvitations;

  return (
    <div className={styles.page}>
      <AccountPageHeader
        eyebrow="Account · Organisation"
        title={model.organisation.name}
        description="Review the active tenant, membership and authorised destinations. Every action is checked again on the server."
      />

      <div className={styles.authorityFlow}>
        <OrganisationAuthorityBand
          id="organisation-authority-heading"
          label="Tenant context"
          title="Organisation authority"
          description="The current tenant, role and plan limits come from a live server read."
          layout="feature"
        >
          <BoundaryBand
            className={styles.contextBand}
            aria-label="Current organisation authority"
            purpose="authority"
          >
            <BoundaryBandRow>
              <BoundaryBandTerm>Active tenant</BoundaryBandTerm>
              <BoundaryBandDetail>
                <span className={styles.breakable}>{model.organisation.slug}</span>
              </BoundaryBandDetail>
            </BoundaryBandRow>
            <BoundaryBandRow>
              <BoundaryBandTerm>Signed-in role</BoundaryBandTerm>
              <BoundaryBandDetail>
                {currentMember ? roleName(currentMember.role) : "Live member record unavailable"}
              </BoundaryBandDetail>
            </BoundaryBandRow>
            <BoundaryBandRow>
              <BoundaryBandTerm>Members</BoundaryBandTerm>
              <BoundaryBandDetail>
                {model.limits.memberCount} / {model.limits.memberLimit}
              </BoundaryBandDetail>
            </BoundaryBandRow>
            <BoundaryBandRow>
              <BoundaryBandTerm>Active Macs</BoundaryBandTerm>
              <BoundaryBandDetail>
                {model.limits.activeMacCount} / {model.limits.activeMacLimit}
              </BoundaryBandDetail>
            </BoundaryBandRow>
            {model.capabilities.viewInvitations ? (
              <BoundaryBandRow>
                <BoundaryBandTerm>Pending invitations</BoundaryBandTerm>
                <BoundaryBandDetail>{model.limits.pendingInvitationCount ?? 0}</BoundaryBandDetail>
              </BoundaryBandRow>
            ) : null}
            <BoundaryBandRow>
              <BoundaryBandTerm>Enforcement</BoundaryBandTerm>
              <BoundaryBandDetail>
                Membership and tenant scope are reloaded for every read and action.
              </BoundaryBandDetail>
            </BoundaryBandRow>
          </BoundaryBand>

          <div className={styles.controlGrid}>
            <div className={styles.subsection}>
              <h3>Active organisation</h3>
              <OrganisationSelector organisations={model.organisations} />
              <p className={styles.secondaryText}>
                URL name: <span className={styles.breakable}>{model.organisation.slug}</span>
              </p>
              {model.capabilities.updateOrganisation ? (
                <details className={styles.progressiveDisclosure}>
                  <summary>Organisation details</summary>
                  <div className={styles.disclosureBody}>
                    <UpdateOrganisationForm
                      name={model.organisation.name}
                      expectedAggregateVersion={model.organisation.aggregateVersion}
                      idempotencyKey={idempotencyKey()}
                    />
                  </div>
                </details>
              ) : null}
            </div>

            <div className={styles.subsection}>
              <h3 id="business-access-heading">Authorised destinations</h3>
              <nav className={styles.linkList} aria-label="Organisation business access">
                {model.links.billing ? (
                  <Link href={model.links.billing} prefetch={false}>
                    Billing and invoices
                  </Link>
                ) : null}
                {model.links.licence ? (
                  <Link href={model.links.licence} prefetch={false}>
                    Organisation licence
                  </Link>
                ) : null}
                {model.links.devices ? (
                  <Link href={model.links.devices} prefetch={false}>
                    Assigned devices
                  </Link>
                ) : null}
              </nav>
              {!model.links.billing && !model.links.licence && !model.links.devices ? (
                <p className={styles.emptyState}>
                  No additional organisation resources are assigned to your role.
                </p>
              ) : null}
            </div>
          </div>
        </OrganisationAuthorityBand>

        <OrganisationAuthorityBand
          id="members-heading"
          label="Role authority"
          title="Members"
          description="Roles are enforced on the server. Open a record only when access needs to change."
          layout={showsInvitations ? "wide" : "feature"}
        >
          {model.members.length > 0 ? (
            <ul className={styles.recordList}>
              {model.members.map((member) => (
                <MemberRecord
                  key={`${member.memberRef ?? member.displayName}:${member.joinedAt}:${member.role}`}
                  member={member}
                  model={model}
                />
              ))}
            </ul>
          ) : (
            <p className={styles.emptyState}>No member records are available.</p>
          )}
        </OrganisationAuthorityBand>

        {showsInvitations ? (
          <OrganisationAuthorityBand
            id="invitations-heading"
            label="Invitation authority"
            title="Invitations"
            description="Expiry, recipient identity and one-time use are checked again at acceptance."
            layout="standard"
          >
            {model.capabilities.inviteMembers ? (
              <details className={styles.progressiveDisclosure}>
                <summary>Invite a member</summary>
                <div className={styles.disclosureBody}>
                  <p>
                    Invitations expire after 48 hours and bind to the verified recipient email
                    address.
                  </p>
                  <InviteMemberForm idempotencyKey={idempotencyKey()} />
                </div>
              </details>
            ) : null}
            {model.capabilities.viewInvitations ? (
              <div className={styles.subsection}>
                <div className={styles.sectionHeader}>
                  <h3>Pending invitations</h3>
                  <p className={styles.telemetry}>
                    {model.limits.pendingInvitationCount ?? 0} awaiting response
                  </p>
                </div>
                {model.invitations.length > 0 ? (
                  <ul className={styles.recordList}>
                    {model.invitations.map((invitation) => (
                      <li
                        className={styles.recordCard}
                        key={`${invitation.actionRef ?? invitation.email}:${invitation.expiresAt}:${invitation.role}`}
                      >
                        <article className={styles.invitationRecord}>
                          <div className={styles.recordHeader}>
                            <div>
                              <h3 className={styles.recordTitle}>{invitation.email}</h3>
                              <p className={styles.secondaryText}>
                                Expires {formatDate(invitation.expiresAt)}
                              </p>
                            </div>
                            <span className={styles.roleBadge}>{roleName(invitation.role)}</span>
                          </div>
                          {invitation.actionRef ? (
                            <InvitationControls
                              invitationRef={invitation.actionRef}
                              resendIdempotencyKey={idempotencyKey()}
                              revokeIdempotencyKey={idempotencyKey()}
                            />
                          ) : null}
                        </article>
                      </li>
                    ))}
                  </ul>
                ) : (
                  <p className={styles.emptyState}>There are no pending invitations.</p>
                )}
              </div>
            ) : null}
          </OrganisationAuthorityBand>
        ) : null}

        {model.capabilities.transferOwnership ? (
          <OrganisationAuthorityBand
            id="ownership-heading"
            label="Owner only"
            title="Ownership controls"
            description="Transfer and deletion remain owner-only and require fresh multi-factor verification."
            layout="feature"
            tone="danger"
          >
            {model.ownershipTransfer.enabled ? (
              <details className={styles.progressiveDisclosure}>
                <summary>Transfer ownership</summary>
                <div className={styles.disclosureBody}>
                  <OwnershipTransferForm
                    members={model.ownershipTransfer.eligibleMembers}
                    expectedAggregateVersion={model.organisation.aggregateVersion}
                    expectedConsequenceRevision={model.organisation.consequenceRevision}
                  />
                </div>
              </details>
            ) : (
              <div className={styles.subsection}>
                <h3>Transfer ownership</h3>
                <p>
                  {model.ownershipTransfer.unavailableReason ??
                    "There is no eligible member to receive ownership."}
                </p>
              </div>
            )}
            <div className={styles.subsection}>
              <h3 id="deletion-heading">Delete organisation</h3>
              <p>{model.deletion.reason}</p>
              <button className={styles.dangerButton} type="button" disabled>
                Delete organisation
              </button>
            </div>
          </OrganisationAuthorityBand>
        ) : null}
      </div>
    </div>
  );
}

export function OrganisationAccountView({ model }: { model: OrganisationAccountPageModel }) {
  switch (model.state) {
    case "unauthenticated":
      return (
        <MessageState title="Organisation" message={model.message}>
          <Link
            className={styles.primaryLink}
            href="/login?next=/account/organisation"
            prefetch={false}
          >
            Sign in
          </Link>
        </MessageState>
      );
    case "no-organisations":
      return (
        <MessageState title="Create an organisation" message={model.message}>
          {model.canCreate ? (
            <CreateOrganisationForm idempotencyKey={idempotencyKey()} />
          ) : (
            <p className={styles.emptyState}>
              A Business entitlement is required before an organisation can be created.
            </p>
          )}
        </MessageState>
      );
    case "selection-required":
      return (
        <MessageState title="Choose an organisation" message={model.message}>
          <OrganisationSelector organisations={model.organisations} />
        </MessageState>
      );
    case "forbidden":
      return (
        <MessageState title="Organisation unavailable" message={model.message}>
          {model.organisations.length > 0 ? (
            <OrganisationSelector organisations={model.organisations} />
          ) : null}
        </MessageState>
      );
    case "degraded":
      return (
        <MessageState title="Organisation temporarily unavailable" message={model.message}>
          <Link className={styles.primaryLink} href="/account/organisation" prefetch={false}>
            Try again
          </Link>
        </MessageState>
      );
    case "ready":
      return <ReadyAccount model={model} />;
    default:
      return unsupportedAccountState(model);
  }
}
