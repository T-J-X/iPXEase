"use client";

import { useEffect, useRef, useState } from "react";
import Link from "next/link";

import { ErrorStateShell } from "@/components/error-states/ErrorStateShell";
import styles from "@/components/error-states/error-state.module.css";
import { reportSafeError } from "@/lib/observability/report-safe-error";
import { toPublicErrorReference } from "@/lib/observability/request-id";

import "./globals.css";

export default function GlobalError({
  error,
  reset,
}: {
  readonly error: Error & { readonly digest?: string };
  readonly reset: () => void;
}) {
  const headingRef = useRef<HTMLHeadingElement>(null);
  const reportedError = useRef<Error | null>(null);
  const [reference, setReference] = useState(() => toPublicErrorReference(error.digest));

  useEffect(() => {
    headingRef.current?.focus();
    if (reportedError.current !== error) {
      reportedError.current = error;
      const report = reportSafeError(error, {
        code: "internal_failure",
        component: "ui",
        routeClass: "unknown",
      });
      setReference(toPublicErrorReference(error.digest) ?? report.reference);
    }
  }, [error]);

  return (
    <html lang="en-GB">
      <head>
        <title>Route interrupted | IPXEase</title>
      </head>
      <body className={styles.errorBody}>
        <main className={`${styles.page} ${styles.fullPage}`} id="main-content">
          <ErrorStateShell
            label="Site recovery"
            title="This route stopped before completing"
            description="The page did not finish. Try it again, or use the reference when contacting support."
            headingRef={headingRef}
            tone="failure"
            {...(reference ? { reference } : {})}
            actions={
              <>
                <button className={styles.primaryAction} type="button" onClick={reset}>
                  Try again
                </button>
                <Link className={styles.secondaryAction} href="/support" prefetch={false}>
                  Contact support
                </Link>
              </>
            }
          />
        </main>
      </body>
    </html>
  );
}
