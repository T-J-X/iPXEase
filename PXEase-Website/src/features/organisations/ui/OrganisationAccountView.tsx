import Link from "next/link";
import type { ReactNode } from "react";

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
      <div className={styles.pageHeader}>
        <p className={styles.eyebrow}>Account</p>
        <h1>{title}</h1>
        <p className={styles.intro}>{message}</p>
      </div>
      {children ? <section className={styles.panel}>{children}</section> : null}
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
      <article aria-labelledby={headingId}>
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
      </article>
    </li>
  );
}

function ReadyAccount({ model }: { model: OrganisationReadyView }) {
  return (
    <div className={styles.page}>
      <header className={styles.pageHeader}>
        <p className={styles.eyebrow}>Account · Organisation</p>
        <h1>{model.organisation.name}</h1>
        <p className={styles.intro}>
          Manage membership and access for this organisation. Permissions are checked again on the
          server for every action.
        </p>
      </header>

      <section className={styles.panel} aria-labelledby="active-organisation">
        <h2 id="active-organisation">Active organisation</h2>
        <OrganisationSelector organisations={model.organisations} />
        <p className={styles.secondaryText}>
          URL name: <span className={styles.breakable}>{model.organisation.slug}</span>
        </p>
      </section>

      <section className={styles.metricGrid} aria-label="Organisation limits">
        <div className={styles.metricCard}>
          <span>Members</span>
          <strong>
            {model.limits.memberCount} / {model.limits.memberLimit}
          </strong>
        </div>
        <div className={styles.metricCard}>
          <span>Active Macs</span>
          <strong>
            {model.limits.activeMacCount} / {model.limits.activeMacLimit}
          </strong>
        </div>
        {model.capabilities.viewInvitations ? (
          <div className={styles.metricCard}>
            <span>Pending invitations</span>
            <strong>{model.limits.pendingInvitationCount ?? 0}</strong>
          </div>
        ) : null}
      </section>

      {model.capabilities.updateOrganisation ? (
        <section className={styles.panel} aria-labelledby="organisation-details">
          <h2 id="organisation-details">Organisation details</h2>
          <UpdateOrganisationForm
            name={model.organisation.name}
            expectedAggregateVersion={model.organisation.aggregateVersion}
            idempotencyKey={idempotencyKey()}
          />
        </section>
      ) : null}

      <section className={styles.panel} aria-labelledby="members-heading">
        <div className={styles.sectionHeader}>
          <div>
            <h2 id="members-heading">Members</h2>
            <p>
              Roles control server-side access. A hidden button never grants or removes permission.
            </p>
          </div>
        </div>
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
      </section>

      {model.capabilities.inviteMembers ? (
        <section className={styles.panel} aria-labelledby="invite-heading">
          <h2 id="invite-heading">Invite a member</h2>
          <p>Invitations expire after 48 hours and bind to the verified recipient email address.</p>
          <InviteMemberForm idempotencyKey={idempotencyKey()} />
        </section>
      ) : null}

      {model.capabilities.viewInvitations ? (
        <section className={styles.panel} aria-labelledby="invitations-heading">
          <h2 id="invitations-heading">Pending invitations</h2>
          {model.invitations.length > 0 ? (
            <ul className={styles.recordList}>
              {model.invitations.map((invitation) => (
                <li
                  className={styles.recordCard}
                  key={`${invitation.actionRef ?? invitation.email}:${invitation.expiresAt}:${invitation.role}`}
                >
                  <article>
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
        </section>
      ) : null}

      <section className={styles.panel} aria-labelledby="business-access-heading">
        <h2 id="business-access-heading">Business access</h2>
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
      </section>

      {model.capabilities.transferOwnership ? (
        <section className={styles.dangerPanel} aria-labelledby="ownership-heading">
          <h2 id="ownership-heading">Transfer ownership</h2>
          {model.ownershipTransfer.enabled ? (
            <OwnershipTransferForm
              members={model.ownershipTransfer.eligibleMembers}
              expectedAggregateVersion={model.organisation.aggregateVersion}
              expectedConsequenceRevision={model.organisation.consequenceRevision}
            />
          ) : (
            <p>
              {model.ownershipTransfer.unavailableReason ??
                "There is no eligible member to receive ownership."}
            </p>
          )}
        </section>
      ) : null}

      {model.capabilities.transferOwnership ? (
        <section className={styles.dangerPanel} aria-labelledby="deletion-heading">
          <h2 id="deletion-heading">Delete organisation</h2>
          <p>{model.deletion.reason}</p>
          <button className={styles.dangerButton} type="button" disabled>
            Delete organisation
          </button>
        </section>
      ) : null}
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
