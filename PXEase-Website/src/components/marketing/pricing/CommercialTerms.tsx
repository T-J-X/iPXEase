import type { PricingPageContent } from "./pricing-view-model";
import styles from "./commercial-experience.module.css";

export function CommercialTerms({ terms }: { terms: PricingPageContent["terms"] }) {
  return (
    <div className={styles.termsSection}>
      <div className={styles.sectionHeader}>
        <h2 className={styles.sectionTitle} id="commercial-terms-title">
          {terms.title}
        </h2>
        <p className={styles.sectionIntroduction}>{terms.introduction}</p>
      </div>

      <ul className={styles.termList}>
        {terms.items.map((item) => (
          <li className={styles.termItem} key={item.id}>
            <div className={styles.termHeading}>
              {item.statusLabel ? <p className={styles.dataLabel}>{item.statusLabel}</p> : null}
              <h3>{item.title}</h3>
            </div>
            <details className={styles.termDisclosure}>
              <summary aria-label={`Read ${item.title}`}>Read details</summary>
              <div className={styles.termBody}>
                <p>{item.description}</p>
                {item.href && item.linkLabel ? (
                  <a className={styles.termLink} href={item.href}>
                    {item.linkLabel}
                  </a>
                ) : null}
              </div>
            </details>
          </li>
        ))}
      </ul>
    </div>
  );
}
