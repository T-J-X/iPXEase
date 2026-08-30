import type { Metadata } from "next";
import Link from "next/link";

import { ErrorStateShell } from "@/components/error-states/ErrorStateShell";
import styles from "@/components/error-states/error-state.module.css";

export const metadata: Metadata = {
  title: "Route not found | IPXEase",
  robots: { follow: false, index: false },
};

export default function NotFound() {
  return (
    <main className={styles.page} id="main-content" tabIndex={-1}>
      <ErrorStateShell
        label="IPXEase / 404"
        title="No boot route for this address"
        description="The address does not match a published IPXEase route. Choose a known path to continue."
        actions={
          <>
            <Link className={styles.primaryAction} href="/" prefetch={false}>
              Home
            </Link>
            <Link className={styles.secondaryAction} href="/product" prefetch={false}>
              Product
            </Link>
            <Link className={styles.secondaryAction} href="/support" prefetch={false}>
              Support
            </Link>
            <Link className={styles.secondaryAction} href="/account" prefetch={false}>
              Account
            </Link>
          </>
        }
      />
    </main>
  );
}
