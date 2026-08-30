// cspell:words trialing

import Link from "next/link";

import { AccountPageHeader } from "@/components/account/account-frame";
import {
  BoundaryBand,
  BoundaryBandDetail,
  BoundaryBandRow,
  BoundaryBandTerm,
} from "@/components/ui/editorial/BoundaryBand";
import type { BillingSummary } from "@/features/billing/public/get-billing-summary";

import type { OrganisationBillingPageModel } from "../public/types";
import {
  OrganisationBillingPortalForm,
  OrganisationInvoiceHandoffForm,
} from "./OrganisationBillingActions";
import { OrganisationAuthorityBand } from "./OrganisationAuthorityBand";
import styles from "./organisation-account.module.css";

const dateFormatter = new Intl.DateTimeFormat("en-GB", {
  dateStyle: "medium",
  timeZone: "Europe/London",
});

function formatDate(value: string | null) {
  if (value === null) return "Not scheduled";
  const date = new Date(value);
  return Number.isNaN(date.getTime()) ? "Not available" : dateFormatter.format(date);
}

function unsupportedSubscriptionStatus(value: never): never {
  void value;
  throw new Error("Unsupported billing subscription status.");
}

function subscriptionStatus(status: BillingSummary["subscriptionStatus"]) {
  switch (status) {
    case "none":
      return "No subscription";
    case "trialing":
      return "Trial";
    case "active":
      return "Active";
    case "past_due":
      return "Payment overdue";
    case "paused":
      return "Paused";
    case "canceled":
      return "Cancelled";
    case "manual_review":
      return "Manual review";
    default:
      return unsupportedSubscriptionStatus(status);
  }
}

function BillingSummaryView({ summary }: { summary: BillingSummary }) {
  return (
    <BoundaryBand
      className={styles.billingSummary}
      aria-label="Organisation billing summary"
      purpose="authority"
    >
      <BoundaryBandRow>
        <BoundaryBandTerm>Plan</BoundaryBandTerm>
        <BoundaryBandDetail>{summary.plan?.displayName ?? "No active plan"}</BoundaryBandDetail>
      </BoundaryBandRow>
      <BoundaryBandRow>
        <BoundaryBandTerm>Status</BoundaryBandTerm>
        <BoundaryBandDetail>{subscriptionStatus(summary.subscriptionStatus)}</BoundaryBandDetail>
      </BoundaryBandRow>
      <BoundaryBandRow>
        <BoundaryBandTerm>Recurring total</BoundaryBandTerm>
        <BoundaryBandDetail>
          {summary.recurringTotal
            ? `${summary.recurringTotal.formattedTotal} per ${summary.recurringTotal.cadence}. ${summary.recurringTotal.taxDisclosure}`
            : "Not available"}
        </BoundaryBandDetail>
      </BoundaryBandRow>
      <BoundaryBandRow>
        <BoundaryBandTerm>Next billing date</BoundaryBandTerm>
        <BoundaryBandDetail>{formatDate(summary.nextBilledAt)}</BoundaryBandDetail>
      </BoundaryBandRow>
      <BoundaryBandRow>
        <BoundaryBandTerm>Current period ends</BoundaryBandTerm>
        <BoundaryBandDetail>{formatDate(summary.currentPeriodEndsAt)}</BoundaryBandDetail>
      </BoundaryBandRow>
      {summary.cancellationEffectiveAt ? (
        <BoundaryBandRow>
          <BoundaryBandTerm>Cancellation effective</BoundaryBandTerm>
          <BoundaryBandDetail>{formatDate(summary.cancellationEffectiveAt)}</BoundaryBandDetail>
        </BoundaryBandRow>
      ) : null}
    </BoundaryBand>
  );
}

export function OrganisationBillingView({ model }: { model: OrganisationBillingPageModel }) {
  const organisationName = "organisationName" in model ? model.organisationName : undefined;
  const title = organisationName ? `${organisationName} billing` : "Organisation billing";
  const ready = model.state === "ready" || model.state === "manual-review";

  return (
    <div className={styles.page}>
      <AccountPageHeader
        eyebrow="Account · Organisation"
        title={title}
        description={model.message}
      />

      {ready ? (
        <div className={styles.authorityFlow}>
          <OrganisationAuthorityBand
            id="billing-summary-heading"
            label="Billing authority"
            title="Plan and renewal"
            description="Plan facts and actions are bound to the same live organisation permission check."
            layout="wide"
            tone={model.state === "manual-review" ? "caution" : "default"}
          >
            {model.state === "manual-review" ? (
              <section
                className={styles.statusNotice}
                data-tone="caution"
                aria-labelledby="billing-review-heading"
              >
                <h3 id="billing-review-heading">Manual review required</h3>
                <p>Billing changes are paused while support reviews the account.</p>
                {model.supportReference ? (
                  <p className={styles.supportReference}>
                    Support reference: <span>{model.supportReference}</span>
                  </p>
                ) : null}
              </section>
            ) : null}
            <BillingSummaryView summary={model.summary} />
            {model.summary.capabilities.canOpenCustomerPortal ? (
              <OrganisationBillingPortalForm />
            ) : null}
          </OrganisationAuthorityBand>

          <OrganisationAuthorityBand
            id="billing-history-heading"
            label="Application records"
            title="Billing history"
            description="Only application-owned references enter this view."
            layout="standard"
          >
            {model.history.state === "degraded" ? (
              <div className={styles.statusNotice} data-tone="info" aria-live="polite">
                <p>Billing history is temporarily unavailable.</p>
                <p className={styles.supportReference}>
                  Support reference: <span>{model.history.supportReference}</span>
                </p>
              </div>
            ) : model.history.items.length === 0 ? (
              <p className={styles.emptyState}>No billing records yet.</p>
            ) : (
              <div className={styles.recordList}>
                {model.history.items.map((item) => (
                  <article
                    className={`${styles.recordCard} ${styles.billingRecord}`}
                    key={item.reference}
                  >
                    <div className={styles.recordHeader}>
                      <div>
                        <h3 className={styles.recordTitle}>{item.description}</h3>
                        <p className={styles.secondaryText}>
                          <time dateTime={item.occurredAt}>{formatDate(item.occurredAt)}</time> ·{" "}
                          {item.status.replaceAll("_", " ")}
                        </p>
                      </div>
                      <strong>{item.formattedTotal}</strong>
                    </div>
                    {item.invoiceAvailable ? (
                      <OrganisationInvoiceHandoffForm reference={item.reference} />
                    ) : null}
                  </article>
                ))}
              </div>
            )}
          </OrganisationAuthorityBand>
        </div>
      ) : (
        <div className={styles.authorityFlow}>
          <OrganisationAuthorityBand
            id="billing-state-heading"
            label="Server state"
            title="No billing change was made"
            layout="feature"
          >
            {model.state === "unauthenticated" ? (
              <Link
                className={styles.primaryLink}
                href="/login?next=/account/organisation/billing"
                prefetch={false}
              >
                Sign in
              </Link>
            ) : model.state === "degraded" && model.retryable ? (
              <Link
                className={styles.primaryLink}
                href="/account/organisation/billing"
                prefetch={false}
              >
                Try again
              </Link>
            ) : (
              <Link className={styles.primaryLink} href="/account/organisation" prefetch={false}>
                Back to organisation
              </Link>
            )}
          </OrganisationAuthorityBand>
        </div>
      )}

      {ready ? (
        <p className={styles.returnLink}>
          <Link className={styles.primaryLink} href="/account/organisation" prefetch={false}>
            Back to organisation
          </Link>
        </p>
      ) : null}
    </div>
  );
}
