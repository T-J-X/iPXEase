import type { ReactNode } from "react";

import styles from "./marketing.module.css";
import type { MarketingHeadingLevel } from "./types";

export type ControlBoundary = {
  id: string;
  operator: ReactNode;
  product: ReactNode;
  router: ReactNode;
  subject: ReactNode;
};

export type ControlBoundaryMatrixProps = {
  boundaries: readonly ControlBoundary[];
  eyebrow: ReactNode;
  headingLevel?: Extract<MarketingHeadingLevel, "h2" | "h3">;
  intro: ReactNode;
  title: ReactNode;
};

export function ControlBoundaryMatrix({
  boundaries,
  eyebrow,
  headingLevel = "h2",
  intro,
  title,
}: ControlBoundaryMatrixProps) {
  const Heading = headingLevel;

  return (
    <section className={styles.matrix}>
      <header className={styles.sectionHeader}>
        <p className={styles.eyebrow}>{eyebrow}</p>
        <Heading className={styles.sectionTitle}>{title}</Heading>
        <p className={styles.sectionIntro}>{intro}</p>
      </header>
      <div className={styles.matrixWrap}>
        <table className={styles.matrixTable}>
          <thead>
            <tr>
              <th scope="col">Boundary</th>
              <th scope="col">IPXEase</th>
              <th scope="col">Router</th>
              <th scope="col">Operator</th>
            </tr>
          </thead>
          <tbody>
            {boundaries.map((boundary) => (
              <tr key={boundary.id}>
                <th scope="row">{boundary.subject}</th>
                <td data-label="IPXEase">
                  <span aria-hidden="true" className={styles.matrixCellLabel}>
                    IPXEase
                  </span>
                  <div className={styles.matrixCellValue}>
                    {boundary.product}
                  </div>
                </td>
                <td data-label="Router">
                  <span aria-hidden="true" className={styles.matrixCellLabel}>
                    Router
                  </span>
                  <div className={styles.matrixCellValue}>
                    {boundary.router}
                  </div>
                </td>
                <td data-label="Operator">
                  <span aria-hidden="true" className={styles.matrixCellLabel}>
                    Operator
                  </span>
                  <div className={styles.matrixCellValue}>
                    {boundary.operator}
                  </div>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </section>
  );
}
