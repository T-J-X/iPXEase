"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import {
  Children,
  cloneElement,
  isValidElement,
  useActionState,
  useEffect,
  useId,
  useRef,
} from "react";
import type { ReactElement, ReactNode } from "react";

import {
  DangerButton,
  PrimaryButton,
  QuietButton,
} from "@/components/ui/Button";
import type { SafeFieldErrorCode } from "@/lib/security/safe-problem";

import styles from "./account.module.css";
import { getActionAnnouncement } from "./presentation";
import type {
  AccountActionResult,
  AccountFormAction,
  AccountReturnPath,
} from "./types";

export type AccountActionVariant = "primary" | "quiet" | "danger";

export interface AccountActionFormProps {
  readonly action: AccountFormAction;
  readonly children?: ReactNode;
  readonly submitLabel: string;
  readonly pendingLabel: string;
  readonly variant?: AccountActionVariant;
  readonly disabled?: boolean;
  readonly successMessage?: string;
  readonly returnPath?: AccountReturnPath;
  readonly refreshOnResult?: boolean;
}

function ActionButton({
  disabled,
  isPending,
  pendingLabel,
  submitLabel,
  variant,
}: {
  readonly disabled: boolean;
  readonly isPending: boolean;
  readonly pendingLabel: string;
  readonly submitLabel: string;
  readonly variant: AccountActionVariant;
}) {
  const props = {
    children: submitLabel,
    disabled,
    isPending,
    pendingLabel,
    type: "submit" as const,
  };

  switch (variant) {
    case "primary":
      return <PrimaryButton {...props} />;
    case "quiet":
      return <QuietButton {...props} />;
    case "danger":
      return <DangerButton {...props} />;
  }
}

export function AccountActionForm({
  action,
  children,
  submitLabel,
  pendingLabel,
  variant = "primary",
  disabled = false,
  successMessage = "The action completed.",
  returnPath = "/account",
  refreshOnResult = true,
}: AccountActionFormProps) {
  const [result, formAction, isPending] = useActionState(action, null);
  const router = useRouter();
  const feedbackId = useId();
  const refreshedRequestId = useRef<string | null>(null);
  const ambiguousResult = ambiguousRetryAfter(result) !== null;

  useEffect(() => {
    if (
      !refreshOnResult ||
      result === null ||
      refreshedRequestId.current === result.requestId ||
      (result.state !== "success" &&
        result.state !== "conflict" &&
        result.state !== "error")
    ) {
      return;
    }

    refreshedRequestId.current = result.requestId;
    router.refresh();
  }, [refreshOnResult, result, router]);

  useEffect(() => {
    if (result?.state !== "validation_error") {
      return;
    }

    const firstIssue = validationIssues(result)[0];
    if (firstIssue?.presentation.id) {
      document.getElementById(firstIssue.presentation.id)?.focus();
    }
  }, [result]);

  return (
    <form
      action={formAction}
      aria-describedby={result === null ? undefined : feedbackId}
      className={styles.form}
    >
      {withFieldErrors(children, result)}
      <ActionButton
        disabled={disabled || ambiguousResult}
        isPending={isPending}
        pendingLabel={pendingLabel}
        submitLabel={submitLabel}
        variant={variant}
      />
      <ActionFeedback
        id={feedbackId}
        returnPath={returnPath}
        result={result}
        successMessage={successMessage}
      />
    </form>
  );
}

export function ActionFeedback<T>({
  id,
  result,
  successMessage = "The action completed.",
  returnPath = "/account",
}: {
  readonly id: string;
  readonly result: AccountActionResult<T> | null;
  readonly successMessage?: string;
  readonly returnPath?: AccountReturnPath;
}) {
  const announcement = getActionAnnouncement(result);
  const retryAfterSeconds = ambiguousRetryAfter(result);

  if (result === null) {
    return <p className={styles.visuallyHidden} id={id} aria-live="polite" />;
  }

  if (
    result.state === "fresh_auth_required" ||
    result.state === "mfa_required"
  ) {
    return (
      <div className={styles.notice} id={id} role="status" aria-atomic="true">
        <p>{announcement}</p>
        <ActionRequestReference requestId={result.requestId} />
        <Link
          className={styles.textLink}
          href={
            result.state === "mfa_required"
              ? `/two-factor?returnTo=${encodeURIComponent(returnPath)}`
              : `/login?returnTo=${encodeURIComponent(returnPath)}`
          }
          prefetch={false}
        >
          Confirm identity
        </Link>
      </div>
    );
  }

  if (
    result.state === "authentication_required" ||
    result.state === "session_expired"
  ) {
    return (
      <div className={styles.notice} id={id} role="alert" aria-atomic="true">
        <p>{announcement}</p>
        <ActionRequestReference requestId={result.requestId} />
        <Link
          className={styles.textLink}
          href={`/login?returnTo=${encodeURIComponent(returnPath)}`}
          prefetch={false}
        >
          Sign in again
        </Link>
      </div>
    );
  }

  if (result.state === "validation_error") {
    const fieldIssues = validationIssues(result);

    return (
      <div className={styles.notice} id={id} role="alert" aria-atomic="true">
        <p>{announcement}</p>
        <ActionRequestReference requestId={result.requestId} />
        {fieldIssues.length > 0 ? (
          <ul>
            {fieldIssues.map(({ field, issue, presentation }) => (
              <li key={`${field}-${issue}`}>
                {presentation.id ? (
                  <Link
                    className={styles.textLink}
                    href={`#${presentation.id}`}
                    prefetch={false}
                  >
                    {presentation.label}: {FIELD_ISSUE_MESSAGES[issue]}
                  </Link>
                ) : (
                  <>
                    {presentation.label}: {FIELD_ISSUE_MESSAGES[issue]}
                  </>
                )}
              </li>
            ))}
          </ul>
        ) : null}
      </div>
    );
  }

  if (result.state === "success") {
    return (
      <p className={styles.notice} id={id} role="status" aria-atomic="true">
        {successMessage}
      </p>
    );
  }

  if (retryAfterSeconds !== null) {
    return (
      <div className={styles.notice} id={id} role="alert" aria-atomic="true">
        <p>
          The billing change may still be processing. Do not submit it again.
          Wait at least {retryAfterSeconds} seconds, then refresh the billing
          status.
        </p>
        <ActionRequestReference requestId={result.requestId} />
        <Link
          className={styles.textLink}
          href="/account/billing"
          prefetch={false}
        >
          Refresh billing status
        </Link>
      </div>
    );
  }

  return (
    <div className={styles.notice} id={id} role="alert" aria-atomic="true">
      <p>{announcement}</p>
      <ActionRequestReference requestId={result.requestId} />
    </div>
  );
}

function ActionRequestReference({ requestId }: { readonly requestId: string }) {
  return (
    <p>
      Request reference:{" "}
      <span className={styles.requestId} translate="no">
        {requestId}
      </span>
    </p>
  );
}

const FIELD_ISSUE_MESSAGES: Readonly<Record<SafeFieldErrorCode, string>> = {
  already_used: "That value is already in use.",
  invalid: "Enter a valid value.",
  mismatch: "The values do not match.",
  required: "Complete this required field.",
  too_long: "Use a shorter value.",
  too_short: "Use a longer value.",
  unsupported: "That value is not supported.",
};

const FIELD_PRESENTATIONS = {
  displayName: { id: "display-name", label: "Display name" },
  productUpdatesEnabled: {
    id: "product-updates-enabled",
    label: "Product updates preference",
  },
  email: { id: "new-email", label: "New email address" },
  currentPassword: { id: "current-password", label: "Current password" },
  password: { id: "new-password", label: "New password" },
  confirmPassword: { id: "confirm-password", label: "Confirm new password" },
  targetOffer: { id: "billing-plan-change", label: "Plan selection" },
  confirmation: { id: null, label: "Confirmation" },
  passkeyId: { id: null, label: "Selected passkey" },
  sessionId: { id: null, label: "Selected session" },
  deviceId: { id: null, label: "Selected device" },
  requestKey: { id: null, label: "Action request" },
  releaseId: { id: null, label: "Selected release" },
  locale: { id: null, label: "Language and region" },
} as const;

type KnownField = keyof typeof FIELD_PRESENTATIONS;

function isKnownField(field: string): field is KnownField {
  return Object.hasOwn(FIELD_PRESENTATIONS, field);
}

function validationIssues<T>(result: AccountActionResult<T>) {
  if (result.state !== "validation_error") {
    return [];
  }

  return Object.entries(result.fieldErrors).flatMap(([field, issues]) => {
    if (!isKnownField(field) || issues === undefined) {
      return [];
    }

    return [...new Set(issues)].map((issue) => ({
      field,
      issue,
      presentation: FIELD_PRESENTATIONS[field],
    }));
  });
}

export function fieldIssueMessage(
  issues: readonly SafeFieldErrorCode[] | undefined,
): string | undefined {
  if (issues === undefined || issues.length === 0) {
    return undefined;
  }

  return [...new Set(issues)]
    .map((issue) => FIELD_ISSUE_MESSAGES[issue])
    .join(" ");
}

function withFieldErrors<T>(
  children: ReactNode,
  result: AccountActionResult<T> | null,
): ReactNode {
  if (result?.state !== "validation_error") {
    return children;
  }

  return Children.map(children, (child) => {
    if (
      !isValidElement<{ id?: unknown; name?: unknown; error?: ReactNode }>(
        child,
      ) ||
      typeof child.type === "string" ||
      typeof child.props.name !== "string" ||
      !isKnownField(child.props.name)
    ) {
      return child;
    }

    const message = fieldIssueMessage(result.fieldErrors[child.props.name]);
    return message === undefined
      ? child
      : cloneElement(
          child as ReactElement<{
            id?: unknown;
            name?: unknown;
            error?: ReactNode;
          }>,
          { error: message },
        );
  });
}

function ambiguousRetryAfter<T>(
  result: AccountActionResult<T> | null,
): number | null {
  return result?.state === "error" &&
    result.problem.code === "temporarily_unavailable" &&
    result.problem.retryAfterSeconds !== undefined
    ? result.problem.retryAfterSeconds
    : null;
}
