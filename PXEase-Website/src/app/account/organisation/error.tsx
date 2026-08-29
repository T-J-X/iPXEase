"use client";

import styles from "@/features/organisations/ui/organisation-account.module.css";

export default function OrganisationAccountError({
  reset,
}: {
  error: Error & { digest?: string };
  reset: () => void;
}) {
  return (
    <div className={styles.page}>
      <header className={styles.pageHeader}>
        <p className={styles.eyebrow}>Account · Organisation</p>
        <h1>Organisation temporarily unavailable</h1>
        <p className={styles.intro} role="alert">
          Live organisation data could not be loaded. No account or access state has changed.
        </p>
      </header>
      <button className={styles.primaryButton} type="button" onClick={reset}>
        Try again
      </button>
    </div>
  );
}
