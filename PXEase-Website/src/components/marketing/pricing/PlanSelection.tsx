import { CheckoutAction, type ApprovedCheckoutAction } from "./CheckoutAction";
import { PriceLine } from "./PricePreviewStatus";
import type { PricingPageViewModel } from "./pricing-view-model";
import styles from "./commercial-experience.module.css";

interface PlanSelectionProps {
  approvedCheckoutAction?: ApprovedCheckoutAction;
  viewModel: PricingPageViewModel;
}

export function PlanSelection({
  approvedCheckoutAction,
  viewModel,
}: PlanSelectionProps) {
  return (
    <ol className={styles.planList} id="plans">
      {viewModel.plans.map((plan) => (
        <li className={styles.plan} data-plan={plan.id} key={plan.id}>
          <p className={styles.routeLabel}>{plan.routeLabel}</p>

          <div className={styles.planIdentity}>
            <h2 className={styles.planName}>{plan.name}</h2>
            <p className={styles.bestFor}>{plan.bestFor}</p>
            <p className={styles.planDescription}>{plan.description}</p>
          </div>

          <div className={styles.planPrice}>
            <PriceLine price={plan.price} />
            <p className={styles.priceSource}>
              {viewModel.content.priceSourceLabels[plan.price.source]}
            </p>
          </div>

          <dl className={styles.entitlements}>
            {plan.entitlements.map((entitlement) => (
              <div className={styles.entitlement} key={entitlement.label}>
                <dt className={styles.entitlementLabel}>{entitlement.label}</dt>
                <dd className={styles.entitlementValue}>{entitlement.value}</dd>
              </div>
            ))}
          </dl>

          <CheckoutAction
            action={plan.action}
            {...(approvedCheckoutAction ? { approvedCheckoutAction } : {})}
            integrationUnavailableReason={
              viewModel.content.commerceUnavailableReason
            }
            planId={plan.id}
          />
        </li>
      ))}
    </ol>
  );
}
