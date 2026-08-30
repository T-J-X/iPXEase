import {
  BoundaryBand,
  BoundaryBandDetail,
  BoundaryBandRow,
  BoundaryBandTerm,
} from "@/components/ui/editorial/BoundaryBand";

import type { PlanId, PricingPageContent } from "./pricing-view-model";
import styles from "./commercial-experience.module.css";

interface PlanComparisonProps {
  comparison: PricingPageContent["comparison"];
  planId: PlanId;
  planName: string;
  scope: "additional" | "primary";
}

const PRIMARY_ROW_COUNT = 5;

export function PlanComparison({ comparison, planId, planName, scope }: PlanComparisonProps) {
  const rows =
    scope === "primary"
      ? comparison.rows.slice(0, PRIMARY_ROW_COUNT)
      : comparison.rows.slice(PRIMARY_ROW_COUNT);

  return (
    <BoundaryBand
      aria-label={`${planName} ${scope} licence boundaries`}
      className={styles.planBoundaries}
      purpose="decision"
    >
      {rows.map((row) => {
        const cell = row.values[planId];

        return (
          <BoundaryBandRow key={row.id}>
            <BoundaryBandTerm>{row.label}</BoundaryBandTerm>
            <BoundaryBandDetail>
              {cell.value}
              {cell.detail ? <span className={styles.cellDetail}>{cell.detail}</span> : null}
            </BoundaryBandDetail>
          </BoundaryBandRow>
        );
      })}
    </BoundaryBand>
  );
}
