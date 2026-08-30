import { PrimaryButton } from "@/components/ui/Button";
import { PrimaryLinkButton } from "@/components/ui/LinkButton";

import type { PlanId, ResolvedPlanAction } from "./pricing-view-model";
import styles from "./commercial-experience.module.css";

export type ApprovedCheckoutAction = (formData: FormData) => Promise<void> | void;

interface CheckoutActionProps {
  action: ResolvedPlanAction;
  approvedCheckoutAction?: ApprovedCheckoutAction;
  integrationUnavailableReason: string;
  planId: PlanId;
  sharedUnavailableDescriptionId?: string;
}

export function CheckoutAction({
  action,
  approvedCheckoutAction,
  integrationUnavailableReason,
  planId,
  sharedUnavailableDescriptionId,
}: CheckoutActionProps) {
  const descriptionId = `${planId}-action-description`;

  if (action.kind === "link") {
    return (
      <div className={styles.planAction}>
        <PrimaryLinkButton
          aria-describedby={action.supportingText ? descriptionId : undefined}
          className={styles.actionControl}
          href={action.href}
        >
          {action.label}
        </PrimaryLinkButton>
        {action.supportingText ? (
          <p className={styles.supportingText} id={descriptionId}>
            {action.supportingText}
          </p>
        ) : null}
      </div>
    );
  }

  if (action.kind === "disabled" || !approvedCheckoutAction) {
    const reason = action.kind === "disabled" ? action.reason : integrationUnavailableReason;
    const unavailableDescriptionId = sharedUnavailableDescriptionId ?? descriptionId;

    return (
      <div className={styles.planAction}>
        <PrimaryButton
          aria-describedby={unavailableDescriptionId}
          className={styles.actionControl}
          disabled
          type="button"
        >
          {action.label}
        </PrimaryButton>
        {sharedUnavailableDescriptionId ? null : (
          <p className={styles.actionReason} id={descriptionId}>
            {reason}
          </p>
        )}
      </div>
    );
  }

  return (
    <form action={approvedCheckoutAction} className={styles.planAction}>
      {/*
        ASVS 2.2.2 / 2.3.1: these public selection keys are untrusted hints.
        W16 revalidates the offer, term, principal, and catalogue server-side.
        No amount, vendor ID, customer ID, or ownership ID enters this form.
      */}
      <input name="offer" type="hidden" value={action.offerKey} />
      <input name="billingTerm" type="hidden" value={action.billingTerm} />
      <PrimaryButton
        aria-describedby={action.supportingText ? descriptionId : undefined}
        className={styles.actionControl}
        type="submit"
      >
        {action.label}
      </PrimaryButton>
      {action.supportingText ? (
        <p className={styles.supportingText} id={descriptionId}>
          {action.supportingText}
        </p>
      ) : null}
    </form>
  );
}
