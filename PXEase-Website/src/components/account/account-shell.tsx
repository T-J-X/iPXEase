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
      <div className={styles.commandStrip} data-account-command-strip="true">
        <div className={styles.commandStripLead}>
          <div>
            <p className={styles.brandLabel}>IPXEase account</p>
            <p className={styles.accountTitle}>Your account</p>
          </div>
          <p className={styles.commandGate}>
            <span className={styles.commandGateLabel}>Protected controls</span>
            <span>Sensitive changes are checked again at confirmation.</span>
          </p>
        </div>
        <AccountNavigation />
      </div>
      <main className={styles.content} id="main-content" tabIndex={-1}>
        <AccountCeremonyProvider>{children}</AccountCeremonyProvider>
      </main>
    </div>
  );
}
