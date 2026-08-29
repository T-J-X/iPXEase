import type { ReactNode } from "react";

import { AccountCeremonyProvider } from "./account-ceremony-context";
import { AccountNavigation } from "./account-navigation";
import styles from "./account.module.css";

export interface AccountShellProps {
  readonly children: ReactNode;
}

export function AccountShell({ children }: AccountShellProps) {
  return (
    <div className={styles.shell}>
      <aside className={styles.rail} aria-label="Account navigation">
        <div className={styles.railInner}>
          <p className={styles.brandLabel}>IPXEase control account</p>
          <p className={styles.accountTitle}>Your account</p>
          <AccountNavigation />
        </div>
      </aside>
      <main className={styles.content} id="main-content" tabIndex={-1}>
        <AccountCeremonyProvider>{children}</AccountCeremonyProvider>
      </main>
    </div>
  );
}
