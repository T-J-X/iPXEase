"use client";

import { useEffect, useRef, useState } from "react";

import { reportSafeError } from "@/lib/observability/report-safe-error";
import { toPublicErrorReference } from "@/lib/observability/request-id";
import type {
  ObservabilityComponent,
  SafeErrorCode,
  SafeRouteClass,
} from "@/lib/observability/types";

import { ErrorStateShell } from "./ErrorStateShell";
import styles from "./error-state.module.css";
import { toSafeRecoveryHref } from "./safe-recovery-href";

export interface RouteErrorStateProps {
  readonly component: ObservabilityComponent;
  readonly description?: string;
  readonly error: Error & { readonly digest?: string };
  readonly errorCode?: SafeErrorCode;
  readonly retry: () => void;
  readonly routeClass?: SafeRouteClass;
  readonly supportHref?: string;
  readonly title?: string;
}

export function RouteErrorState({
  component,
  description = "No sensitive data was included in this report. Retry the operation or continue to support.",
  error,
  errorCode = "internal_failure",
  retry,
  routeClass = "unknown",
  supportHref = "/support",
  title = "This control path stopped safely",
}: RouteErrorStateProps) {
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
        code: errorCode,
        component,
        routeClass,
      });
      setReference(toPublicErrorReference(error.digest) ?? report.reference);
    }
  }, [component, error, errorCode, routeClass]);

  return (
    <ErrorStateShell
      title={title}
      description={description}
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
          <a
            className={styles.secondaryAction}
            href={toSafeRecoveryHref(supportHref)}
          >
            Go to support
          </a>
        </>
      }
    />
  );
}
