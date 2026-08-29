import { PLAN_IDS, type PricingPageContent } from "./pricing-view-model";
import styles from "./commercial-experience.module.css";

interface PlanComparisonProps {
  comparison: PricingPageContent["comparison"];
  planNames: Readonly<Record<(typeof PLAN_IDS)[number], string>>;
}

export function PlanComparison({ comparison, planNames }: PlanComparisonProps) {
  return (
    <section aria-labelledby="plan-comparison-title" className={styles.section}>
      <div className={styles.sectionHeader}>
        <h2 className={styles.sectionTitle} id="plan-comparison-title">
          {comparison.title}
        </h2>
        <p className={styles.sectionIntroduction}>{comparison.introduction}</p>
      </div>

      <table className={styles.comparisonTable}>
        <caption>{comparison.caption}</caption>
        <thead>
          <tr>
            <th scope="col">Entitlement</th>
            {PLAN_IDS.map((planId) => (
              <th scope="col" key={planId}>
                {planNames[planId]}
              </th>
            ))}
          </tr>
        </thead>
        <tbody>
          {comparison.rows.map((row) => (
            <tr key={row.id}>
              <th scope="row">{row.label}</th>
              {PLAN_IDS.map((planId) => {
                const cell = row.values[planId];
                return (
                  <td key={planId}>
                    {cell.value}
                    {cell.detail ? (
                      <span className={styles.cellDetail}>{cell.detail}</span>
                    ) : null}
                  </td>
                );
              })}
            </tr>
          ))}
        </tbody>
      </table>

      <div className={styles.comparisonRecords}>
        {comparison.rows.map((row) => (
          <article className={styles.record} key={row.id}>
            <h3 className={styles.recordTitle}>{row.label}</h3>
            <dl className={styles.recordValues}>
              {PLAN_IDS.map((planId) => {
                const cell = row.values[planId];
                return (
                  <div className={styles.recordValue} key={planId}>
                    <dt>{planNames[planId]}</dt>
                    <dd>
                      {cell.value}
                      {cell.detail ? (
                        <span className={styles.cellDetail}>{cell.detail}</span>
                      ) : null}
                    </dd>
                  </div>
                );
              })}
            </dl>
          </article>
        ))}
      </div>
    </section>
  );
}
