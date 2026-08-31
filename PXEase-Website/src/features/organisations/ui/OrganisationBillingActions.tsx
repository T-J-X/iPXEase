"use client";

import { useActionState } from "react";

import {
  openOrganisationBillingPortalAction,
  openOrganisationInvoiceAction,
} from "../server/actions";
import { INITIAL_ORGANISATION_FORM_STATE, type OrganisationFormActionState } from "../public/types";
import styles from "./organisation-account.module.css";

function BillingActionFeedback({ state }: { state: OrganisationFormActionState }) {
  if (!state.message) return null;
  return (
    <div className={styles.actionError} role="alert" aria-live="assertive">
      <p>{state.message}</p>
      {state.requestId ? (
        <p className={styles.supportReference}>
          Support reference: <span>{state.requestId}</span>
        </p>
      ) : null}
    </div>
  );
}

export function OrganisationInvoiceHandoffForm({ reference }: { reference: string }) {
  const [state, action, pending] = useActionState(
    openOrganisationInvoiceAction,
    INITIAL_ORGANISATION_FORM_STATE,
  );

  return (
    <form className={styles.smallActionForm} action={action}>
      <input type="hidden" name="reference" value={reference} />
      <button className={styles.textButton} type="submit" disabled={pending}>
        {pending ? "Opening…" : "View invoice"}
      </button>
      <BillingActionFeedback state={state} />
    </form>
  );
}

export function OrganisationBillingPortalForm() {
  const [state, action, pending] = useActionState(
    openOrganisationBillingPortalAction,
    INITIAL_ORGANISATION_FORM_STATE,
  );

  return (
    <form className={`${styles.stackForm} ${styles.billingPortalForm}`} action={action}>
      <button className={styles.primaryButton} type="submit" disabled={pending}>
        {pending ? "Opening…" : "Manage billing"}
      </button>
      <BillingActionFeedback state={state} />
    </form>
  );
}
