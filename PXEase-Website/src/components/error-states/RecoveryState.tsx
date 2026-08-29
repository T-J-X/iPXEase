import { ErrorStateShell } from "./ErrorStateShell";
import styles from "./error-state.module.css";
import { toSafeRecoveryHref } from "./safe-recovery-href";

export type RecoveryStateKind =
  | "action-required"
  | "degraded"
  | "entitlement-expired"
  | "failed"
  | "maintenance"
  | "offline"
  | "paused"
  | "provisioning"
  | "recalled"
  | "session-expired";

export interface RecoveryAction {
  readonly href: string;
  readonly label: string;
}

export interface RecoveryStateProps {
  readonly kind: RecoveryStateKind;
  readonly primaryAction?: RecoveryAction;
  readonly reference?: string;
  readonly secondaryAction?: RecoveryAction;
}

const COPY: Record<
  RecoveryStateKind,
  { readonly description: string; readonly title: string }
> = {
  "action-required": {
    title: "Action required",
    description:
      "A safe next step is waiting for you. Review the details before continuing.",
  },
  degraded: {
    title: "Live account data is temporarily unavailable",
    description:
      "Cached information may remain visible, but changes and new entitlement elevation are paused.",
  },
  "entitlement-expired": {
    title: "This entitlement has expired",
    description:
      "New protected downloads are unavailable. Review licensing options or contact support.",
  },
  failed: {
    title: "The operation failed safely",
    description:
      "No completion was recorded. Retry when ready or use the reference when contacting support.",
  },
  maintenance: {
    title: "IPXEase is in maintenance",
    description:
      "Protected operations are paused while the service is checked. Existing local work is unaffected.",
  },
  offline: {
    title: "You appear to be offline",
    description:
      "Reconnect to refresh live account, licensing, and download state.",
  },
  paused: {
    title: "This operation is paused",
    description:
      "Nothing is progressing in the background. Resume only when the stated requirement is satisfied.",
  },
  provisioning: {
    title: "Payment is confirmed; licence setup is still reconciling",
    description:
      "There is no need to pay again. Refresh later or contact support if the delay continues.",
  },
  recalled: {
    title: "This release is not available",
    description:
      "The release was recalled and cannot be downloaded. Choose a currently supported release.",
  },
  "session-expired": {
    title: "Your session has expired",
    description:
      "Sign in again before continuing. The interrupted protected action was not completed.",
  },
};

export function RecoveryState({
  kind,
  primaryAction,
  reference,
  secondaryAction,
}: RecoveryStateProps) {
  const copy = COPY[kind];

  return (
    <ErrorStateShell
      title={copy.title}
      description={copy.description}
      {...(reference ? { reference } : {})}
      actions={
        primaryAction || secondaryAction ? (
          <>
            {primaryAction ? (
              <a
                className={styles.primaryAction}
                href={toSafeRecoveryHref(primaryAction.href)}
              >
                {primaryAction.label}
              </a>
            ) : null}
            {secondaryAction ? (
              <a
                className={styles.secondaryAction}
                href={toSafeRecoveryHref(secondaryAction.href)}
              >
                {secondaryAction.label}
              </a>
            ) : null}
          </>
        ) : null
      }
    />
  );
}
