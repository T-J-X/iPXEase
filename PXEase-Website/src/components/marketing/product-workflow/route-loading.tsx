import styles from "./product-workflow.module.css";

type RouteLoadingProps = Readonly<{
  routeLabel: string;
}>;

export function RouteLoading({ routeLabel }: RouteLoadingProps) {
  return (
    <section
      className={styles.routeLoading}
      aria-live="polite"
      aria-busy="true"
    >
      <p className={styles.eyebrow}>Reviewed content</p>
      <h1>Loading {routeLabel} evidence…</h1>
      <p>The route is waiting for its current claim and media records.</p>
      <div className={styles.loadingTrace} aria-hidden="true">
        <span />
        <span />
        <span />
        <span />
      </div>
    </section>
  );
}
