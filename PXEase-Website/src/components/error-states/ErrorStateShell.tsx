import type { ReactNode, Ref } from "react";

import { IPXEaseWordmark } from "@/components/brand/IPXEaseWordmark";
import { toPublicErrorReference } from "@/lib/observability/request-id";

import styles from "./error-state.module.css";

export interface ErrorStateShellProps {
  readonly actions?: ReactNode;
  readonly description: string;
  readonly headingRef?: Ref<HTMLHeadingElement>;
  readonly label?: string;
  readonly reference?: string;
  readonly title: string;
  readonly tone?: "failure" | "info" | "neutral" | "process" | "warning";
}

export function ErrorStateShell({
  actions,
  description,
  headingRef,
  label = "IPXEase / recovery",
  reference,
  title,
  tone = "neutral",
}: ErrorStateShellProps) {
  const safeReference = toPublicErrorReference(reference);

  return (
    <section className={styles.shell} aria-labelledby="ipxease-error-title">
      <div className={styles.identity}>
        <IPXEaseWordmark className={styles.wordmark} />
        <p className={styles.stateLabel} data-state-tone={tone}>
          {label}
        </p>
      </div>
      <div className={styles.threshold}>
        <div className={styles.headingPane}>
          <h1
            className={styles.title}
            id="ipxease-error-title"
            ref={headingRef}
            tabIndex={headingRef ? -1 : undefined}
          >
            {title}
          </h1>
        </div>
        <div className={styles.recoveryPane}>
          <p className={styles.description}>{description}</p>
          {safeReference ? <p className={styles.reference}>Reference: {safeReference}</p> : null}
          {actions ? <div className={styles.actions}>{actions}</div> : null}
        </div>
      </div>
    </section>
  );
}
