import type { Metadata } from "next";

import { ErrorStateShell } from "@/components/error-states/ErrorStateShell";
import styles from "@/components/error-states/error-state.module.css";

export const metadata: Metadata = {
  title: "Route not found | IPXEase",
  robots: { follow: false, index: false },
};

export default function NotFound() {
  return (
    <main className={styles.page}>
      <ErrorStateShell
        label="IPXEase / 404"
        title="No boot route for this address"
        description="The address does not match a published IPXEase route. Choose a known path to continue."
        actions={
          <>
            <a className={styles.primaryAction} href="/">
              Home
            </a>
            <a className={styles.secondaryAction} href="/product">
              Product
            </a>
            <a className={styles.secondaryAction} href="/support">
              Support
            </a>
            <a className={styles.secondaryAction} href="/account">
              Account
            </a>
          </>
        }
      />
    </main>
  );
}
