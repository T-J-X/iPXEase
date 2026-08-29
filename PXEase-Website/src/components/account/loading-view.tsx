import { SkeletonBlock } from "@/components/ui/Skeleton";

import styles from "./account.module.css";

export function AccountLoadingView() {
  return (
    <div aria-busy="true" aria-live="polite" className={styles.content}>
      <div className={styles.pageHeader}>
        <p className={styles.eyebrow}>Account</p>
        <h1 className={styles.pageTitle}>Loading secure account data…</h1>
        <p className={styles.pageDeck}>
          Entitlement, licence and security state is being checked.
        </p>
      </div>
      <span className={styles.visuallyHidden}>
        Loading secure account data.
      </span>
      <div className={styles.overviewGrid} aria-hidden="true">
        <SkeletonBlock className={styles.skeleton} />
        <SkeletonBlock className={styles.skeleton} />
        <SkeletonBlock className={styles.skeleton} />
      </div>
    </div>
  );
}
