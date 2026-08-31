import type { CommercialFaqContent } from "./pricing-view-model";
import styles from "./commercial-experience.module.css";

export function CommercialFaq({
  faq,
  headingId,
}: {
  faq: CommercialFaqContent;
  headingId: string;
}) {
  return (
    <section aria-labelledby={headingId} className={styles.section}>
      <div className={styles.sectionHeader}>
        <h2 className={styles.sectionTitle} id={headingId}>
          {faq.title}
        </h2>
        <p className={styles.sectionIntroduction}>{faq.introduction}</p>
      </div>
      <div className={styles.faqList}>
        {faq.items.map((item) => (
          <details className={styles.faqItem} key={item.id}>
            <summary>{item.question}</summary>
            <div className={styles.faqAnswer}>
              <p>{item.answer}</p>
              {item.href && item.linkLabel ? (
                <a className={styles.termLink} href={item.href}>
                  {item.linkLabel}
                </a>
              ) : null}
            </div>
          </details>
        ))}
      </div>
    </section>
  );
}
