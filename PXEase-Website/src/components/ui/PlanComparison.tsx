import type { ReactNode } from "react";

import {
  ResponsiveRecords,
  type ResponsiveRecordColumns,
} from "./ResponsiveRecords";
import styles from "./commerce.module.css";

export type PlanComparisonPlan = {
  id: string;
  label: string;
};

export type PlanComparisonRow = {
  detail?: ReactNode;
  id: string;
  label: ReactNode;
  values: Readonly<Record<string, ReactNode>>;
};

export type PlanComparisonProps = {
  caption: string;
  plans: readonly PlanComparisonPlan[];
  rows: readonly PlanComparisonRow[];
};

function renderCapability(row: PlanComparisonRow) {
  return (
    <span className={styles.comparisonLabel}>
      <span className={styles.comparisonTitle}>{row.label}</span>
      {row.detail ? (
        <span className={styles.comparisonDetail}>{row.detail}</span>
      ) : null}
    </span>
  );
}

function createColumns(
  plans: readonly PlanComparisonPlan[],
): ResponsiveRecordColumns<PlanComparisonRow> {
  return [
    {
      cell: renderCapability,
      header: "Capability",
      id: "capability",
    },
    ...plans.map((plan) => ({
      cell: (row: PlanComparisonRow) => row.values[plan.id] ?? "Not specified",
      header: plan.label,
      id: plan.id,
    })),
  ];
}

export function PlanComparison({ caption, plans, rows }: PlanComparisonProps) {
  const columns = createColumns(plans);

  return (
    <ResponsiveRecords
      caption={caption}
      columns={columns}
      getRowKey={(row) => row.id}
      rows={rows}
    />
  );
}
