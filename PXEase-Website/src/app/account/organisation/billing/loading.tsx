import styles from "@/features/organisations/ui/organisation-account.module.css";

export default function OrganisationBillingLoading() {
  return (
    <div className={styles.page} aria-busy="true">
      <header className={styles.pageHeader}>
        <p className={styles.eyebrow}>Account · Organisation</p>
        <h1>Loading billing access</h1>
        <output className={styles.intro} aria-live="polite">
          Checking current role and billing access…
        </output>
      </header>
    </div>
  );
}
