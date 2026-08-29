import styles from "./error-state.module.css";

export interface LoadingStateProps {
  readonly label?: string;
}

export function LoadingState({
  label = "Loading the latest state…",
}: LoadingStateProps) {
  return (
    <section
      className={styles.loading}
      aria-busy="true"
      aria-live="polite"
      role="status"
    >
      <div className={styles.loadingInner}>
        <span className={styles.indicator} aria-hidden="true" />
        <span>{label}</span>
      </div>
    </section>
  );
}
