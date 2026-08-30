import { CheckoutAction, type ApprovedCheckoutAction } from "./CheckoutAction";
import { PlanComparison } from "./PlanComparison";
import { PriceLine } from "./PricePreviewStatus";
import { ProBillingSelector } from "./ProBillingSelector";
import type { PricingPageViewModel } from "./pricing-view-model";
import styles from "./commercial-experience.module.css";

interface PlanSelectionProps {
  approvedCheckoutAction?: ApprovedCheckoutAction;
  availabilityDescriptionId?: string;
  viewModel: PricingPageViewModel;
}

export function PlanSelection({
  approvedCheckoutAction,
  availabilityDescriptionId,
  viewModel,
}: PlanSelectionProps) {
  return (
    <ol aria-label="Plans and licence boundaries" className={styles.commercialRegister} id="plans">
      {viewModel.plans.map((plan) => (
        <li className={styles.planRecord} data-plan={plan.id} id={`${plan.id}-plan`} key={plan.id}>
          <div className={styles.planLead}>
            <p className={styles.routeLabel}>{plan.routeLabel}</p>
            <h3 className={styles.planName}>{plan.name}</h3>
            <p className={styles.bestFor}>{plan.bestFor}</p>
            <p className={styles.planDescription}>{plan.description}</p>

            <div className={styles.planPrice}>
              <PriceLine price={plan.price} />
              <p className={styles.priceSource}>
                {viewModel.content.priceSourceLabels[plan.price.source]}
              </p>
            </div>

            {plan.id === "pro" ? (
              <ProBillingSelector
                annualComparison={viewModel.content.annualComparison}
                billingTerm={viewModel.billingTerm}
                content={viewModel.content.termSelector}
              />
            ) : null}

            <CheckoutAction
              action={plan.action}
              {...(approvedCheckoutAction ? { approvedCheckoutAction } : {})}
              {...(plan.action.kind === "disabled" &&
              plan.action.reason === viewModel.content.commerceUnavailableReason &&
              availabilityDescriptionId
                ? { sharedUnavailableDescriptionId: availabilityDescriptionId }
                : {})}
              integrationUnavailableReason={viewModel.content.commerceUnavailableReason}
              planId={plan.id}
            />
          </div>

          <div className={styles.planRights}>
            <PlanComparison
              comparison={viewModel.content.comparison}
              planId={plan.id}
              planName={plan.name}
              scope="primary"
            />

            <details className={styles.rightsDisclosure}>
              <summary>{`Full ${plan.name} rights and terms`}</summary>
              <div className={styles.rightsDisclosureBody}>
                <p className={styles.disclosureLabel}>Published plan rights</p>
                <dl className={styles.rightsList}>
                  {plan.entitlements.map((entitlement) => (
                    <div className={styles.rightsRow} key={entitlement.label}>
                      <dt>{entitlement.label}</dt>
                      <dd>{entitlement.value}</dd>
                    </div>
                  ))}
                </dl>

                <p className={styles.disclosureLabel}>Additional licence boundaries</p>
                <PlanComparison
                  comparison={viewModel.content.comparison}
                  planId={plan.id}
                  planName={plan.name}
                  scope="additional"
                />
              </div>
            </details>
          </div>
        </li>
      ))}
    </ol>
  );
}
