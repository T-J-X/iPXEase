import type { ReactNode, Ref } from "react";

import { toPublicErrorReference } from "@/lib/observability/request-id";

import styles from "./error-state.module.css";

export interface ErrorStateShellProps {
  readonly actions?: ReactNode;
  readonly description: string;
  readonly headingRef?: Ref<HTMLHeadingElement>;
  readonly label?: string;
  readonly reference?: string;
  readonly title: string;
}

export function ErrorStateShell({
  actions,
  description,
  headingRef,
  label = "IPXEase / recovery",
  reference,
  title,
}: ErrorStateShellProps) {
  const safeReference = toPublicErrorReference(reference);

  return (
    <section className={styles.shell} aria-labelledby="ipxease-error-title">
      <div className={styles.trace} aria-hidden="true">
        {label}
      </div>
      <h1
        className={styles.title}
        id="ipxease-error-title"
        ref={headingRef}
        tabIndex={headingRef ? -1 : undefined}
      >
        {title}
      </h1>
      <p className={styles.description}>{description}</p>
      {safeReference ? (
        <p className={styles.reference}>Reference: {safeReference}</p>
      ) : null}
      {actions ? <div className={styles.actions}>{actions}</div> : null}
    </section>
  );
}
