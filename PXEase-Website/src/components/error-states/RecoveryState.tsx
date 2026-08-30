import { ErrorStateShell } from "./ErrorStateShell";
import styles from "./error-state.module.css";
import { toSafeRecoveryHref } from "./safe-recovery-href";

export type RecoveryStateKind =
  | "action-required"
  | "degraded"
  | "entitlement-expired"
  | "failed"
  | "forbidden"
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
  { readonly description: string; readonly label: string; readonly title: string }
> = {
  "action-required": {
    label: "Action required",
    title: "Action required",
    description: "A safe next step is waiting for you. Review the details before continuing.",
  },
  degraded: {
    label: "Service degraded",
    title: "Live account data is temporarily unavailable",
    description:
      "Existing information may remain visible. Changes and new entitlement elevation are paused until live checks recover.",
  },
  "entitlement-expired": {
    label: "Entitlement expired",
    title: "This entitlement has expired",
    description:
      "New protected downloads are unavailable. Review licensing options or contact support.",
  },
  failed: {
    label: "Action failed",
    title: "The operation failed safely",
    description:
      "No completion was recorded. Retry when ready or use the reference when contacting support.",
  },
  forbidden: {
    label: "Access unavailable",
    title: "You cannot continue on this route",
    description:
      "Your current session does not permit this action. Return to your account or sign in with an authorised account.",
  },
  maintenance: {
    label: "Maintenance",
    title: "IPXEase is in maintenance",
    description:
      "Protected operations are paused while the service is checked. Existing local work is unaffected.",
  },
  offline: {
    label: "Connection unavailable",
    title: "You appear to be offline",
    description: "Reconnect to refresh live account, licensing, and download state.",
  },
  paused: {
    label: "Action paused",
    title: "This operation is paused",
    description:
      "Nothing is progressing in the background. Resume only when the stated requirement is satisfied.",
  },
  provisioning: {
    label: "Provisioning in progress",
    title: "Payment is confirmed; licence setup is still reconciling",
    description:
      "There is no need to pay again. Refresh later or contact support if the delay continues.",
  },
  recalled: {
    label: "Release recalled",
    title: "This release is not available",
    description:
      "The release was recalled and cannot be downloaded. Choose a currently supported release.",
  },
  "session-expired": {
    label: "Session expired",
    title: "Your session has expired",
    description:
      "Sign in again before continuing. The interrupted protected action was not completed.",
  },
};

const TONE: Record<RecoveryStateKind, "failure" | "info" | "process" | "warning"> = {
  "action-required": "warning",
  degraded: "warning",
  "entitlement-expired": "warning",
  failed: "failure",
  forbidden: "info",
  maintenance: "info",
  offline: "info",
  paused: "info",
  provisioning: "process",
  recalled: "warning",
  "session-expired": "info",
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
      label={copy.label}
      title={copy.title}
      description={copy.description}
      tone={TONE[kind]}
      {...(reference ? { reference } : {})}
      actions={
        primaryAction || secondaryAction ? (
          <>
            {primaryAction ? (
              <a className={styles.primaryAction} href={toSafeRecoveryHref(primaryAction.href)}>
                {primaryAction.label}
              </a>
            ) : null}
            {secondaryAction ? (
              <a className={styles.secondaryAction} href={toSafeRecoveryHref(secondaryAction.href)}>
                {secondaryAction.label}
              </a>
            ) : null}
          </>
        ) : null
      }
    />
  );
}
