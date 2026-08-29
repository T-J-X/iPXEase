// cspell:words trialing

import Link from "next/link";

import type { BillingSummary } from "@/features/billing/public/get-billing-summary";

import type { OrganisationBillingPageModel } from "../public/types";
import {
  OrganisationBillingPortalForm,
  OrganisationInvoiceHandoffForm,
} from "./OrganisationBillingActions";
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
    <dl className={styles.definitionList}>
      <div>
        <dt>Plan</dt>
        <dd>{summary.plan?.displayName ?? "No active plan"}</dd>
      </div>
      <div>
        <dt>Status</dt>
        <dd>{subscriptionStatus(summary.subscriptionStatus)}</dd>
      </div>
      <div>
        <dt>Recurring total</dt>
        <dd>
          {summary.recurringTotal
            ? `${summary.recurringTotal.formattedTotal} per ${summary.recurringTotal.cadence}. ${summary.recurringTotal.taxDisclosure}`
            : "Not available"}
        </dd>
      </div>
      <div>
        <dt>Next billing date</dt>
        <dd>{formatDate(summary.nextBilledAt)}</dd>
      </div>
      <div>
        <dt>Current period ends</dt>
        <dd>{formatDate(summary.currentPeriodEndsAt)}</dd>
      </div>
      {summary.cancellationEffectiveAt ? (
        <div>
          <dt>Cancellation effective</dt>
          <dd>{formatDate(summary.cancellationEffectiveAt)}</dd>
        </div>
      ) : null}
    </dl>
  );
}

export function OrganisationBillingView({ model }: { model: OrganisationBillingPageModel }) {
  const organisationName = "organisationName" in model ? model.organisationName : undefined;
  const title = organisationName ? `${organisationName} billing` : "Organisation billing";
  const ready = model.state === "ready" || model.state === "manual-review";

  return (
    <div className={styles.page}>
      <header className={styles.pageHeader}>
        <p className={styles.eyebrow}>Account · Organisation</p>
        <h1>{title}</h1>
        <p className={styles.intro}>{model.message}</p>
      </header>

      {ready ? (
        <>
          {model.state === "manual-review" ? (
            <section className={styles.actionError} aria-labelledby="billing-review-heading">
              <h2 id="billing-review-heading">Manual review required</h2>
              <p>Billing changes are paused while support reviews the account.</p>
              {model.supportReference ? (
                <p className={styles.supportReference}>
                  Support reference: <span>{model.supportReference}</span>
                </p>
              ) : null}
            </section>
          ) : null}

          <section className={styles.panel} aria-labelledby="billing-summary-heading">
            <div className={styles.sectionHeader}>
              <div>
                <p className={styles.eyebrow}>Business</p>
                <h2 id="billing-summary-heading">Plan and renewal</h2>
              </div>
            </div>
            <BillingSummaryView summary={model.summary} />
            {model.summary.capabilities.canOpenCustomerPortal ? (
              <OrganisationBillingPortalForm />
            ) : null}
          </section>

          <section className={styles.panel} aria-labelledby="billing-history-heading">
            <div className={styles.sectionHeader}>
              <div>
                <p className={styles.eyebrow}>Records</p>
                <h2 id="billing-history-heading">Billing history</h2>
              </div>
            </div>
            {model.history.state === "degraded" ? (
              <div className={styles.actionError} aria-live="polite">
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
                  <article className={styles.recordCard} key={item.reference}>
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
          </section>
        </>
      ) : (
        <section className={styles.panel}>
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
        </section>
      )}

      {ready ? (
        <p>
          <Link className={styles.primaryLink} href="/account/organisation" prefetch={false}>
            Back to organisation
          </Link>
        </p>
      ) : null}
    </div>
  );
}
