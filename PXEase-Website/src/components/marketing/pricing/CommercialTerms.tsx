import type { PricingPageContent } from "./pricing-view-model";
import styles from "./commercial-experience.module.css";

export function CommercialTerms({
  terms,
}: {
  terms: PricingPageContent["terms"];
}) {
  return (
    <section
      aria-labelledby="commercial-terms-title"
      className={styles.section}
    >
      <div className={styles.sectionHeader}>
        <h2 className={styles.sectionTitle} id="commercial-terms-title">
          {terms.title}
        </h2>
        <p className={styles.sectionIntroduction}>{terms.introduction}</p>
      </div>

      <ul className={styles.termList}>
        {terms.items.map((item) => (
          <li className={styles.termItem} key={item.id}>
            {item.statusLabel ? (
              <p className={styles.dataLabel}>{item.statusLabel}</p>
            ) : null}
            <h3>{item.title}</h3>
            <p>{item.description}</p>
            {item.href && item.linkLabel ? (
              <a className={styles.termLink} href={item.href}>
                {item.linkLabel}
              </a>
            ) : null}
          </li>
        ))}
      </ul>
    </section>
  );
}
