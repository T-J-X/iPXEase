import type { ReactNode } from "react";

import styles from "./organisation-account.module.css";

export interface OrganisationAuthorityBandProps {
  readonly children: ReactNode;
  readonly description?: string;
  readonly id: string;
  readonly label: string;
  readonly layout?: "feature" | "standard" | "wide";
  readonly title: string;
  readonly tone?: "default" | "caution" | "danger";
}

export function OrganisationAuthorityBand({
  children,
  description,
  id,
  label,
  layout = "feature",
  title,
  tone = "default",
}: OrganisationAuthorityBandProps) {
  return (
    <section
      className={styles.authorityBand}
      data-layout={layout}
      data-tone={tone}
      aria-labelledby={id}
    >
      <header className={styles.bandHeader}>
        <p className={styles.bandLabel}>{label}</p>
        <h2 id={id}>{title}</h2>
        {description ? <p className={styles.bandDescription}>{description}</p> : null}
      </header>
      <div className={styles.bandContent}>{children}</div>
    </section>
  );
}
