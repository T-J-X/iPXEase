import Link from "next/link";

import styles from "./account.module.css";
import { AccountActionForm } from "./account-action-form";
import {
  CancellationPreviewControl,
  PlanChangePreviewControl,
} from "./billing-preview-controls";
import {
  AccountDefinitionList,
  AccountNotice,
  AccountPageHeader,
  AccountSection,
  AccountStatus,
  SafeProblemNotice,
} from "./account-frame";
import { formatAccountDateTime } from "./presentation";
import type {
  AccountFormAction,
  BillingHistoryItemViewModel,
  BillingViewModel,
  CancellationPreviewViewModel,
  PlanChangePreviewViewModel,
} from "./types";

export interface AccountBillingProps {
  readonly model: BillingViewModel;
  readonly openCustomerPortalAction: AccountFormAction;
  readonly previewPlanChangeAction: AccountFormAction<PlanChangePreviewViewModel>;
  readonly applyPlanChangeAction: AccountFormAction;
  readonly previewCancellationAction: AccountFormAction<CancellationPreviewViewModel>;
  readonly applyCancellationAction: AccountFormAction;
}

export function AccountBilling({
  model,
  openCustomerPortalAction,
  previewPlanChangeAction,
  applyPlanChangeAction,
  previewCancellationAction,
  applyCancellationAction,
}: AccountBillingProps) {
  const mutationsAvailable = model.availability === "ready";

  return (
    <>
      <AccountPageHeader
        eyebrow="Billing projection"
        title="Billing"
        description="Review the plan and transaction summary projected from Paddle. Amounts, ownership, proration and portal access are always checked by the server."
      />

      {model.problem ? <SafeProblemNotice problem={model.problem} /> : null}

      {!mutationsAvailable ? (
        <AccountNotice title="Billing changes are paused" role="alert">
          <p>
            Existing projected access continues according to policy, but no
            portal, plan change or cancellation request will pretend to succeed
            while the billing service is unavailable.
          </p>
        </AccountNotice>
      ) : null}

      <AccountSection title="Current plan">
        <div className={styles.surface}>
          <BillingStatus status={model.status} />
          <AccountDefinitionList
            items={[
              { label: "Plan", value: model.planName ?? "No billing plan" },
              {
                label: "Recurring total",
                value: model.recurringTotal ?? "Not applicable",
              },
              {
                label: "Billing interval",
                value: model.billingInterval ?? "Not applicable",
              },
              {
                label: "Next renewal",
                value: formatAccountDateTime(model.renewsAt),
              },
              {
                label: "Access ends",
                value: formatAccountDateTime(model.accessEndsAt),
              },
            ]}
          />
          <p className={styles.muted}>
            Localised totals, tax and proration come from Paddle.
            Browser-supplied prices or customer references are never accepted as
            authority.
          </p>
        </div>
      </AccountSection>

      <AccountSection
        title="Manage billing"
        description="Sensitive changes require fresh authentication and may require MFA based on risk."
      >
        <div className={styles.surfaceGrid}>
          <div className={styles.surface}>
            <h3 className={styles.surfaceTitle}>Payment methods & invoices</h3>
            <p className={styles.bodyCopy}>
              Open an authorised Paddle portal session created for the signed-in
              principal. No customer ID is accepted from this page.
            </p>
            {model.canOpenPortal && mutationsAvailable ? (
              <AccountActionForm
                action={openCustomerPortalAction}
                pendingLabel="Opening secure portal…"
                returnPath="/account/billing"
                submitLabel="Open billing portal"
                successMessage="The secure billing portal is ready."
              />
            ) : (
              <p className={styles.muted}>The billing portal is unavailable.</p>
            )}
          </div>

          <div className={styles.surface}>
            <h3 className={styles.surfaceTitle}>Change plan</h3>
            <p className={styles.bodyCopy}>
              Review Paddle's current price, tax and proration before confirming
              a plan change.
            </p>
            {model.canChangePlan &&
            model.planChangeOptions.length > 0 &&
            mutationsAvailable ? (
              <PlanChangePreviewControl
                applyAction={applyPlanChangeAction}
                options={model.planChangeOptions}
                previewAction={previewPlanChangeAction}
              />
            ) : (
              <p className={styles.muted}>A plan change is not available.</p>
            )}
          </div>

          <div className={styles.surface}>
            <h3 className={styles.surfaceTitle}>Cancel subscription</h3>
            <p className={styles.bodyCopy}>
              Cancellation defaults to the end of the paid period. The preview
              shows the exact access end date before confirmation.
            </p>
            {model.canCancel && mutationsAvailable ? (
              <details>
                <summary className={styles.summary}>
                  Review cancellation
                </summary>
                <div className={styles.detailsBody}>
                  <CancellationPreviewControl
                    applyAction={applyCancellationAction}
                    previewAction={previewCancellationAction}
                  />
                </div>
              </details>
            ) : (
              <p className={styles.muted}>Cancellation is not available.</p>
            )}
          </div>
        </div>
      </AccountSection>

      <AccountSection title="Billing history">
        {model.history.length > 0 ? (
          <ul className={styles.recordList}>
            {model.history.map((item) => (
              <BillingHistoryRecord item={item} key={item.id} />
            ))}
          </ul>
        ) : (
          <AccountNotice title="No billing history">
            <p>No billing records are currently projected for this account.</p>
          </AccountNotice>
        )}
        <p>
          <Link
            className={styles.textLink}
            href="/legal/refunds"
            prefetch={false}
          >
            Read the cancellation and refund policy
          </Link>
        </p>
      </AccountSection>
    </>
  );
}

function BillingStatus({
  status,
}: {
  readonly status: BillingViewModel["status"];
}) {
  const presentation = {
    unavailable: [
      "Unavailable",
      "neutral",
      "Live billing status could not be checked.",
    ],
    none: [
      "No plan",
      "neutral",
      "No Paddle billing relationship is projected.",
    ],
    trial: [
      "Product trial",
      "neutral",
      "This no-card trial is not a Paddle subscription.",
    ],
    active: ["Active", "positive", "The subscription is active."],
    past_due: [
      "Payment needs attention",
      "warning",
      "The subscription is in a bounded past-due state.",
    ],
    paused: [
      "Paused",
      "warning",
      "The billing authority reports this subscription as paused.",
    ],
    cancel_scheduled: [
      "Cancellation scheduled",
      "warning",
      "The subscription will not renew after the confirmed end date.",
    ],
    cancelled: ["Cancelled", "neutral", "The subscription no longer renews."],
    refunded: [
      "Refunded",
      "neutral",
      "The payment projection records a refund.",
    ],
    manual_review: [
      "Manual review",
      "warning",
      "Billing needs review before another change can be made.",
    ],
  } as const;
  const [label, tone, summary] = presentation[status];

  return (
    <AccountStatus label={label} tone={tone}>
      <p>{summary}</p>
    </AccountStatus>
  );
}

function BillingHistoryRecord({
  item,
}: {
  readonly item: BillingHistoryItemViewModel;
}) {
  return (
    <li className={styles.record}>
      <div className={styles.recordHeader}>
        <h3 className={styles.recordTitle}>{item.description}</h3>
        <span className={styles.telemetry}>
          {formatBillingHistoryStatus(item.status)}
        </span>
      </div>
      <AccountDefinitionList
        items={[
          { label: "Reference", value: item.reference },
          { label: "Occurred", value: formatAccountDateTime(item.issuedAt) },
          { label: "Total", value: item.total },
          {
            label: "Invoice",
            value: item.invoiceAvailable
              ? "Available in the billing portal"
              : "Not available",
          },
        ]}
      />
    </li>
  );
}

function formatBillingHistoryStatus(
  status: BillingHistoryItemViewModel["status"],
): string {
  const labels = {
    completed: "Completed",
    disputed: "Disputed",
    paid: "Paid",
    partially_refunded: "Partially refunded",
    refunded: "Refunded",
  } as const;

  return labels[status];
}
