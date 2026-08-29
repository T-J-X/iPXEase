import styles from "@/features/organisations/ui/organisation-account.module.css";

export default function OrganisationAccountLoading() {
  return (
    <div className={styles.page} aria-busy="true">
      <header className={styles.pageHeader}>
        <p className={styles.eyebrow}>Account · Organisation</p>
        <h1>Loading organisation</h1>
        <output className={styles.intro} aria-live="polite">
          Loading current membership and permissions…
        </output>
      </header>
    </div>
  );
}
