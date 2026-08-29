"use client";

import { useActionState, useId } from "react";

import { DangerButton, QuietButton } from "@/components/ui/Button";
import { RadioGroup } from "@/components/ui/RadioGroup";

import {
  AccountActionForm,
  ActionFeedback,
  fieldIssueMessage,
} from "./account-action-form";
import { AccountDefinitionList, AccountNotice } from "./account-frame";
import styles from "./account.module.css";
import { formatAccountDateTime } from "./presentation";
import type {
  AccountFormAction,
  CancellationPreviewViewModel,
  PlanChangeOptionViewModel,
  PlanChangePreviewViewModel,
} from "./types";

export interface PlanChangePreviewControlProps {
  readonly options: readonly PlanChangeOptionViewModel[];
  readonly previewAction: AccountFormAction<PlanChangePreviewViewModel>;
  readonly applyAction: AccountFormAction;
}

export function PlanChangePreviewControl({
  options,
  previewAction,
  applyAction,
}: PlanChangePreviewControlProps) {
  const [result, formAction, isPending] = useActionState(previewAction, null);
  const feedbackId = useId();
  const preview = result?.state === "success" ? result.data : null;
  const defaultValue = options.find((option) => !option.disabled)?.value;
  const targetOfferError =
    result?.state === "validation_error"
      ? fieldIssueMessage(result.fieldErrors.targetOffer)
      : undefined;

  return (
    <div className={styles.section}>
      <form
        action={formAction}
        aria-describedby={
          result !== null && result.state !== "success" ? feedbackId : undefined
        }
        className={styles.form}
      >
        <RadioGroup
          {...(defaultValue === undefined ? {} : { defaultValue })}
          hint="The server reloads the authoritative price, tax and subscription before creating a preview."
          id="billing-plan-change"
          error={targetOfferError}
          legend="Choose a plan to preview"
          name="targetOffer"
          options={options}
          required
        />
        <QuietButton
          isPending={isPending}
          pendingLabel="Preparing preview…"
          type="submit"
        >
          Preview plan change
        </QuietButton>
      </form>

      <ActionFeedback
        id={feedbackId}
        returnPath="/account/billing"
        result={result?.state === "success" ? null : result}
      />

      {preview ? (
        <div aria-live="polite" className={styles.notice}>
          <h4 className={styles.noticeTitle}>Plan change preview</h4>
          <AccountDefinitionList
            items={[
              { label: "New plan", value: preview.targetLabel },
              {
                label: "Charge now",
                value: preview.chargeNow ?? "No immediate charge",
              },
              {
                label: "Charge-now tax",
                value: preview.chargeNowTaxDisclosure ?? "Not applicable",
              },
              {
                label: "Next charge",
                value: preview.nextCharge ?? "Not available",
              },
              {
                label: "Next charge date",
                value: formatAccountDateTime(preview.nextChargeAt),
              },
              {
                label: "Next-charge tax",
                value: preview.nextChargeTaxDisclosure ?? "Not applicable",
              },
              {
                label: "Effective",
                value: formatAccountDateTime(preview.effectiveAt),
              },
              {
                label: "Preview expires",
                value: formatAccountDateTime(preview.expiresAt),
              },
            ]}
          />
          <AccountActionForm
            action={applyAction}
            pendingLabel="Applying plan change…"
            returnPath="/account/billing"
            submitLabel={`Confirm change to ${preview.targetLabel}`}
          >
            <input
              name="targetOffer"
              type="hidden"
              value={preview.targetOffer}
            />
            <input
              name="expectedTargetLabel"
              type="hidden"
              value={preview.targetLabel}
            />
            <input
              name="expectedChargeNow"
              type="hidden"
              value={preview.chargeNow ?? ""}
            />
            <input
              name="expectedChargeNowTaxDisclosure"
              type="hidden"
              value={preview.chargeNowTaxDisclosure ?? ""}
            />
            <input
              name="expectedNextCharge"
              type="hidden"
              value={preview.nextCharge ?? ""}
            />
            <input
              name="expectedNextChargeAt"
              type="hidden"
              value={preview.nextChargeAt ?? ""}
            />
            <input
              name="expectedNextChargeTaxDisclosure"
              type="hidden"
              value={preview.nextChargeTaxDisclosure ?? ""}
            />
            <input
              name="expectedEffectiveAt"
              type="hidden"
              value={preview.effectiveAt}
            />
            <input
              name="expectedExpiresAt"
              type="hidden"
              value={preview.expiresAt}
            />
          </AccountActionForm>
        </div>
      ) : null}
    </div>
  );
}

export interface CancellationPreviewControlProps {
  readonly previewAction: AccountFormAction<CancellationPreviewViewModel>;
  readonly applyAction: AccountFormAction;
}

export function CancellationPreviewControl({
  previewAction,
  applyAction,
}: CancellationPreviewControlProps) {
  const [result, formAction, isPending] = useActionState(previewAction, null);
  const feedbackId = useId();
  const preview = result?.state === "success" ? result.data : null;

  return (
    <div className={styles.section}>
      <form
        action={formAction}
        aria-describedby={
          result !== null && result.state !== "success" ? feedbackId : undefined
        }
        className={styles.form}
      >
        <DangerButton
          isPending={isPending}
          pendingLabel="Preparing preview…"
          type="submit"
        >
          Preview cancellation
        </DangerButton>
      </form>

      <ActionFeedback
        id={feedbackId}
        returnPath="/account/billing"
        result={result?.state === "success" ? null : result}
      />

      {preview ? (
        <div aria-live="polite" className={styles.notice}>
          <h4 className={styles.noticeTitle}>Cancellation preview</h4>
          <AccountDefinitionList
            items={[
              {
                label: "Access ends",
                value: formatAccountDateTime(preview.accessEndsAt),
              },
              {
                label: "Cancellation effective",
                value: formatAccountDateTime(preview.effectiveAt),
              },
              {
                label: "Preview expires",
                value: formatAccountDateTime(preview.expiresAt),
              },
            ]}
          />
          <AccountNotice title="Review before confirming">
            <p>
              The subscription will stop renewing at the stated boundary. This
              preview does not change billing until you confirm below.
            </p>
          </AccountNotice>
          <AccountActionForm
            action={applyAction}
            pendingLabel="Cancelling subscription…"
            returnPath="/account/billing"
            submitLabel="Confirm cancellation"
            variant="danger"
          >
            <input
              name="expectedAccessEndsAt"
              type="hidden"
              value={preview.accessEndsAt}
            />
            <input
              name="expectedEffectiveAt"
              type="hidden"
              value={preview.effectiveAt}
            />
            <input
              name="expectedExpiresAt"
              type="hidden"
              value={preview.expiresAt}
            />
          </AccountActionForm>
        </div>
      ) : null}
    </div>
  );
}
