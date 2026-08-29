"use client";

import { useEffect, useRef, useState } from "react";

import { ErrorStateShell } from "@/components/error-states/ErrorStateShell";
import styles from "@/components/error-states/error-state.module.css";
import { reportSafeError } from "@/lib/observability/report-safe-error";
import { toPublicErrorReference } from "@/lib/observability/request-id";

export default function GlobalError({
  error,
  retry,
}: {
  readonly error: Error & { readonly digest?: string };
  readonly retry: () => void;
}) {
  const headingRef = useRef<HTMLHeadingElement>(null);
  const reportedError = useRef<Error | null>(null);
  const [reference, setReference] = useState(() =>
    toPublicErrorReference(error.digest),
  );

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
    <html lang="en">
      <head>
        <title>Control path failed | IPXEase</title>
      </head>
      <body>
        <main className={styles.page}>
          <ErrorStateShell
            title="The control path failed safely"
            description="No completion is being claimed. Try the route again, or use the reference when contacting support."
            headingRef={headingRef}
            {...(reference ? { reference } : {})}
            actions={
              <>
                <button
                  className={styles.primaryAction}
                  type="button"
                  onClick={retry}
                >
                  Try again
                </button>
                <a className={styles.secondaryAction} href="/support">
                  Go to support
                </a>
              </>
            }
          />
        </main>
      </body>
    </html>
  );
}
