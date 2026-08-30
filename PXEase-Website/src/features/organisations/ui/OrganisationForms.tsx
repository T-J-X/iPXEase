"use client";

import { useActionState, useId } from "react";

import {
  acceptOrganisationInvitationAction,
  changeOrganisationMemberRoleAction,
  createOrganisationAction,
  inviteOrganisationMemberAction,
  removeOrganisationMemberAction,
  resendOrganisationInvitationAction,
  revokeOrganisationInvitationAction,
  selectOrganisationAction,
  transferOrganisationOwnershipAction,
  updateOrganisationAction,
} from "../server/actions";
import {
  INITIAL_ORGANISATION_FORM_STATE,
  type AssignableOrganisationRole,
  type OrganisationFormActionState,
  type OrganisationOption,
} from "../public/types";
import styles from "./organisation-account.module.css";

type FormAction = (
  previousState: OrganisationFormActionState,
  formData: FormData,
) => Promise<OrganisationFormActionState>;

function useOrganisationAction(action: FormAction) {
  return useActionState(action, INITIAL_ORGANISATION_FORM_STATE);
}

function ActionFeedback({
  state,
  pending,
}: {
  state: OrganisationFormActionState;
  pending: boolean;
}) {
  const message = pending ? "Saving…" : state.message;
  if (!message) return null;

  if (state.status === "error") {
    return (
      <div className={styles.actionError} role="alert" aria-live="assertive">
        <p>{message}</p>
        {state.requestId ? (
          <p className={styles.supportReference}>
            Support reference: <span>{state.requestId}</span>
          </p>
        ) : null}
      </div>
    );
  }

  return (
    <output className={styles.actionStatus} aria-live="polite">
      <span>{message}</span>
      {state.requestId ? (
        <span className={styles.supportReference}>
          Support reference: <span>{state.requestId}</span>
        </span>
      ) : null}
    </output>
  );
}

function FieldErrors({
  state,
  field,
  id,
}: {
  state: OrganisationFormActionState;
  field: string;
  id: string;
}) {
  const errors = state.fieldErrors?.[field];
  if (!errors?.length) return null;

  return (
    <ul className={styles.fieldErrors} id={id}>
      {errors.map((error) => (
        <li key={error}>{error}</li>
      ))}
    </ul>
  );
}

function SubmitButton({
  children,
  pending,
  dangerous = false,
}: {
  children: string;
  pending: boolean;
  dangerous?: boolean;
}) {
  return (
    <button
      className={dangerous ? styles.dangerButton : styles.primaryButton}
      type="submit"
      disabled={pending}
    >
      {pending ? "Working…" : children}
    </button>
  );
}

const ROLE_OPTIONS: readonly Readonly<{
  value: AssignableOrganisationRole;
  label: string;
}>[] = [
  { value: "admin", label: "Admin" },
  { value: "billing", label: "Billing" },
  { value: "member", label: "Member" },
];

export function OrganisationSelector({
  organisations,
}: {
  organisations: readonly OrganisationOption[];
}) {
  const [state, action, pending] = useOrganisationAction(selectOrganisationAction);
  const selectId = useId();

  return (
    <form className={styles.inlineForm} action={action}>
      <div className={styles.compactField}>
        <label htmlFor={selectId}>Active organisation</label>
        <select
          id={selectId}
          name="organisationId"
          defaultValue={
            organisations.find((organisation) => organisation.active)?.id ?? organisations[0]?.id
          }
          required
        >
          {organisations.map((organisation) => (
            <option key={organisation.id} value={organisation.id}>
              {organisation.name}
            </option>
          ))}
        </select>
      </div>
      <SubmitButton pending={pending}>Switch</SubmitButton>
      <ActionFeedback state={state} pending={pending} />
    </form>
  );
}

export function CreateOrganisationForm({ idempotencyKey }: { idempotencyKey: string }) {
  const [state, action, pending] = useOrganisationAction(createOrganisationAction);
  const nameId = useId();
  const slugId = useId();
  const nameErrorId = `${nameId}-error`;
  const slugHintId = `${slugId}-hint`;
  const slugErrorId = `${slugId}-error`;

  return (
    <form className={`${styles.stackForm} ${styles.createForm}`} action={action}>
      <input type="hidden" name="idempotencyKey" value={idempotencyKey} />
      <div className={styles.field}>
        <label htmlFor={nameId}>Organisation name</label>
        <input
          id={nameId}
          name="name"
          autoComplete="organization"
          minLength={2}
          maxLength={120}
          required
          aria-invalid={Boolean(state.fieldErrors?.name)}
          aria-describedby={state.fieldErrors?.name ? nameErrorId : undefined}
        />
        <FieldErrors state={state} field="name" id={nameErrorId} />
      </div>
      <div className={styles.field}>
        <label htmlFor={slugId}>Organisation URL name</label>
        <input
          id={slugId}
          name="slug"
          inputMode="url"
          minLength={3}
          maxLength={64}
          pattern="[a-z0-9]+(?:-[a-z0-9]+)*"
          required
          aria-invalid={Boolean(state.fieldErrors?.slug)}
          aria-describedby={`${slugHintId}${state.fieldErrors?.slug ? ` ${slugErrorId}` : ""}`}
        />
        <p className={styles.hint} id={slugHintId}>
          Lowercase letters, numbers, and single hyphens.
        </p>
        <FieldErrors state={state} field="slug" id={slugErrorId} />
      </div>
      <SubmitButton pending={pending}>Create organisation</SubmitButton>
      <ActionFeedback state={state} pending={pending} />
    </form>
  );
}

export function UpdateOrganisationForm({
  name,
  expectedAggregateVersion,
  idempotencyKey,
}: {
  name: string;
  expectedAggregateVersion: string;
  idempotencyKey: string;
}) {
  const [state, action, pending] = useOrganisationAction(updateOrganisationAction);
  const nameId = useId();
  const nameErrorId = `${nameId}-error`;

  return (
    <form className={`${styles.stackForm} ${styles.identityForm}`} action={action}>
      <input type="hidden" name="expectedAggregateVersion" value={expectedAggregateVersion} />
      <input type="hidden" name="idempotencyKey" value={idempotencyKey} />
      <div className={styles.field}>
        <label htmlFor={nameId}>Organisation name</label>
        <input
          id={nameId}
          name="name"
          autoComplete="organization"
          defaultValue={name}
          minLength={2}
          maxLength={120}
          required
          aria-invalid={Boolean(state.fieldErrors?.name)}
          aria-describedby={state.fieldErrors?.name ? nameErrorId : undefined}
        />
        <FieldErrors state={state} field="name" id={nameErrorId} />
      </div>
      <SubmitButton pending={pending}>Save organisation</SubmitButton>
      <ActionFeedback state={state} pending={pending} />
    </form>
  );
}

export function InviteMemberForm({ idempotencyKey }: { idempotencyKey: string }) {
  const [state, action, pending] = useOrganisationAction(inviteOrganisationMemberAction);
  const emailId = useId();
  const roleId = useId();
  const emailErrorId = `${emailId}-error`;
  const roleErrorId = `${roleId}-error`;

  return (
    <form className={`${styles.stackForm} ${styles.inviteForm}`} action={action}>
      <input type="hidden" name="idempotencyKey" value={idempotencyKey} />
      <div className={styles.field}>
        <label htmlFor={emailId}>Email address</label>
        <input
          id={emailId}
          name="email"
          type="email"
          autoComplete="email"
          maxLength={320}
          required
          aria-invalid={Boolean(state.fieldErrors?.email)}
          aria-describedby={state.fieldErrors?.email ? emailErrorId : undefined}
        />
        <FieldErrors state={state} field="email" id={emailErrorId} />
      </div>
      <div className={styles.field}>
        <label htmlFor={roleId}>Role</label>
        <select
          id={roleId}
          name="role"
          defaultValue="member"
          required
          aria-invalid={Boolean(state.fieldErrors?.role)}
          aria-describedby={state.fieldErrors?.role ? roleErrorId : undefined}
        >
          {ROLE_OPTIONS.map((role) => (
            <option key={role.value} value={role.value}>
              {role.label}
            </option>
          ))}
        </select>
        <FieldErrors state={state} field="role" id={roleErrorId} />
      </div>
      <SubmitButton pending={pending}>Send invitation</SubmitButton>
      <ActionFeedback state={state} pending={pending} />
    </form>
  );
}

function InvitationActionForm({
  invitationRef,
  idempotencyKey,
  kind,
}: {
  invitationRef: string;
  idempotencyKey: string;
  kind: "resend" | "revoke";
}) {
  const serverAction =
    kind === "resend" ? resendOrganisationInvitationAction : revokeOrganisationInvitationAction;
  const [state, action, pending] = useOrganisationAction(serverAction);

  return (
    <form className={styles.smallActionForm} action={action}>
      <input type="hidden" name="invitationRef" value={invitationRef} />
      <input type="hidden" name="idempotencyKey" value={idempotencyKey} />
      <button
        className={kind === "revoke" ? styles.textDangerButton : styles.textButton}
        type="submit"
        disabled={pending}
      >
        {pending ? "Working…" : kind === "resend" ? "Resend" : "Revoke"}
      </button>
      <ActionFeedback state={state} pending={pending} />
    </form>
  );
}

export function InvitationControls(props: {
  invitationRef: string;
  resendIdempotencyKey: string;
  revokeIdempotencyKey: string;
}) {
  return (
    <div className={styles.recordActions}>
      <InvitationActionForm
        invitationRef={props.invitationRef}
        idempotencyKey={props.resendIdempotencyKey}
        kind="resend"
      />
      <InvitationActionForm
        invitationRef={props.invitationRef}
        idempotencyKey={props.revokeIdempotencyKey}
        kind="revoke"
      />
    </div>
  );
}

export function MemberRoleForm({
  memberId,
  currentRole,
  expectedAggregateVersion,
  expectedConsequenceRevision,
}: {
  memberId: string;
  currentRole: AssignableOrganisationRole;
  expectedAggregateVersion: string;
  expectedConsequenceRevision: string;
}) {
  const [state, action, pending] = useOrganisationAction(changeOrganisationMemberRoleAction);
  const roleId = useId();

  return (
    <form className={styles.inlineForm} action={action}>
      <input type="hidden" name="memberId" value={memberId} />
      <input type="hidden" name="expectedAggregateVersion" value={expectedAggregateVersion} />
      <input type="hidden" name="expectedConsequenceRevision" value={expectedConsequenceRevision} />
      <div className={styles.compactField}>
        <label htmlFor={roleId}>Change role</label>
        <select id={roleId} name="role" defaultValue={currentRole} required>
          {ROLE_OPTIONS.map((role) => (
            <option key={role.value} value={role.value}>
              {role.label}
            </option>
          ))}
        </select>
      </div>
      <SubmitButton pending={pending}>Save role</SubmitButton>
      <ActionFeedback state={state} pending={pending} />
    </form>
  );
}

export function MemberRemovalForm({
  memberId,
  memberName,
  expectedAggregateVersion,
  expectedConsequenceRevision,
  consequence,
  assignedLicences,
  assignedDevices,
}: {
  memberId: string;
  memberName: string;
  expectedAggregateVersion: string;
  expectedConsequenceRevision: string;
  consequence: string;
  assignedLicences: number;
  assignedDevices: number;
}) {
  const [state, action, pending] = useOrganisationAction(removeOrganisationMemberAction);
  const confirmationId = useId();

  return (
    <form className={styles.dangerForm} action={action}>
      <input type="hidden" name="memberId" value={memberId} />
      <input type="hidden" name="expectedAggregateVersion" value={expectedAggregateVersion} />
      <input type="hidden" name="expectedConsequenceRevision" value={expectedConsequenceRevision} />
      <p className={styles.consequence}>
        {consequence === "release_assignments_and_queue_device_deactivations"
          ? `${assignedLicences} assigned ${assignedLicences === 1 ? "licence" : "licences"} will be released and deactivation will be queued for ${assignedDevices} assigned ${assignedDevices === 1 ? "Mac" : "Macs"}.`
          : "Organisation access and assignments will be removed."}
      </p>
      <label className={styles.checkboxLabel} htmlFor={confirmationId}>
        <input id={confirmationId} type="checkbox" name="confirmation" value="confirm" required />
        Remove {memberName} and apply these consequences
      </label>
      <SubmitButton pending={pending} dangerous>
        Remove member
      </SubmitButton>
      <ActionFeedback state={state} pending={pending} />
    </form>
  );
}

export function OwnershipTransferForm({
  members,
  expectedAggregateVersion,
  expectedConsequenceRevision,
}: {
  members: readonly Readonly<{ memberId: string; displayName: string }>[];
  expectedAggregateVersion: string;
  expectedConsequenceRevision: string;
}) {
  const [state, action, pending] = useOrganisationAction(transferOrganisationOwnershipAction);
  const targetId = useId();
  const confirmationId = useId();

  return (
    <form className={`${styles.dangerForm} ${styles.ownershipForm}`} action={action}>
      <input type="hidden" name="expectedAggregateVersion" value={expectedAggregateVersion} />
      <input type="hidden" name="expectedConsequenceRevision" value={expectedConsequenceRevision} />
      <div className={styles.field}>
        <label htmlFor={targetId}>New owner</label>
        <select id={targetId} name="targetMemberId" required>
          {members.map((member) => (
            <option key={member.memberId} value={member.memberId}>
              {member.displayName}
            </option>
          ))}
        </select>
      </div>
      <p className={styles.consequence}>
        The current owner will become an admin. Both the previous and new owner will receive a
        security notification.
      </p>
      <label className={styles.checkboxLabel} htmlFor={confirmationId}>
        <input id={confirmationId} type="checkbox" name="confirmation" value="confirm" required />I
        understand that this immediately changes the organisation owner
      </label>
      <SubmitButton pending={pending} dangerous>
        Transfer ownership
      </SubmitButton>
      <ActionFeedback state={state} pending={pending} />
    </form>
  );
}

export function AcceptInvitationForm({
  invitationRef,
  idempotencyKey,
}: {
  invitationRef: string;
  idempotencyKey: string;
}) {
  const [state, action, pending] = useOrganisationAction(acceptOrganisationInvitationAction);

  return (
    <form className={`${styles.stackForm} ${styles.acceptForm}`} action={action}>
      <input type="hidden" name="invitationRef" value={invitationRef} />
      <input type="hidden" name="idempotencyKey" value={idempotencyKey} />
      <SubmitButton pending={pending}>Accept invitation</SubmitButton>
      <ActionFeedback state={state} pending={pending} />
    </form>
  );
}
