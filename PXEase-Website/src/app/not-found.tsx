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
        label="Error 404"
        title="No boot route for this address"
        description="We could not match this address to a published IPXEase route. Return home or choose a known route."
        actions={
          <>
            <Link className={styles.primaryAction} href="/" prefetch={false}>
              Return home
            </Link>
            <Link className={styles.secondaryAction} href="/product" prefetch={false}>
              View product
            </Link>
            <Link className={styles.secondaryAction} href="/support" prefetch={false}>
              Get support
            </Link>
            <Link className={styles.secondaryAction} href="/account" prefetch={false}>
              Open account
            </Link>
          </>
        }
      />
    </main>
  );
}
