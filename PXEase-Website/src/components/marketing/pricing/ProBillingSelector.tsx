import { SecondaryButton } from "@/components/ui/Button";
import { RadioGroup } from "@/components/ui/RadioGroup";

import type { BillingTerm, PricingPageContent } from "./pricing-view-model";
import styles from "./commercial-experience.module.css";

interface ProBillingSelectorProps {
  billingTerm: BillingTerm;
  content: PricingPageContent["termSelector"];
  annualComparison: PricingPageContent["annualComparison"];
}

export function ProBillingSelector({
  billingTerm,
  content,
  annualComparison,
}: ProBillingSelectorProps) {
  return (
    <form className={styles.termForm} action="/pricing#plans" method="get">
      <RadioGroup
        defaultValue={billingTerm}
        id="pro-billing-term"
        legend={content.legend}
        name="billing"
        options={[
          {
            id: "monthly",
            label: content.monthlyLabel,
            value: "monthly",
          },
          {
            id: "annual",
            label: content.annualLabel,
            value: "annual",
            description: (
              <span>
                <strong>{annualComparison.label}</strong>{" "}
                {annualComparison.detail}
              </span>
            ),
          },
        ]}
        required
      />
      <SecondaryButton className={styles.selectorSubmit} type="submit">
        {content.submitLabel}
      </SecondaryButton>
    </form>
  );
}
