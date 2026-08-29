"use client";

import { useEffect, useRef } from "react";

import type { AuthActionView } from "./auth-action-view";
import { authProblemCopy } from "./auth-action-view";
import styles from "./auth-forms.module.css";

type AuthActionFeedbackProps = {
  pending?: boolean;
  view: AuthActionView;
  successMessage: string;
};

export function AuthActionFeedback({
  pending = false,
  view,
  successMessage,
}: AuthActionFeedbackProps) {
  const summaryRef = useRef<HTMLDivElement>(null);
  const problemCopy = authProblemCopy(view);
  const firstInvalidField = Object.keys(view.fieldErrors)[0];

  useEffect(() => {
    if (pending || (view.status !== "error" && view.status !== "challenge")) {
      return;
    }

    const field = firstInvalidField
      ? document.getElementById(firstInvalidField)
      : null;

    if (field instanceof HTMLElement) {
      field.focus();
      return;
    }

    summaryRef.current?.focus();
  }, [firstInvalidField, pending, view.problem, view.status]);

  if (view.status === "success") {
    return (
      <p className={styles.success} role="status" aria-live="polite">
        {successMessage}
      </p>
    );
  }

  if (!problemCopy) {
    return <div className={styles.feedbackReserve} aria-hidden="true" />;
  }

  return (
    <div
      ref={summaryRef}
      className={styles.errorSummary}
      role={Object.keys(view.fieldErrors).length === 0 ? "alert" : undefined}
      tabIndex={-1}
    >
      <p>{problemCopy}</p>
      {Object.keys(view.fieldErrors).length > 0 ? (
        <ul>
          {Object.entries(view.fieldErrors).map(([field, message]) => (
            <li key={field}>
              <a href={`#${field}`}>{message}</a>
            </li>
          ))}
        </ul>
      ) : null}
    </div>
  );
}
