"use client";

// cspell:words Faccount Fsecurity

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useCallback, useEffect, useId, useRef, useState, useTransition } from "react";
import type { FormEvent, RefObject } from "react";

import { DangerButton, QuietButton } from "@/components/ui/Button";
import { CopyButton } from "@/components/ui/CopyButton";
import type {
  RecoveryRevealOperationStatusDto,
  RecoveryRevealPublicStatus,
} from "@/contracts/gateways/auth-state";
import type { PrepareRecoveryCodeRegenerationResult } from "@/features/auth/public/contracts";
import {
  readRecoveryCodesRevealStatus,
  revealRecoveryCodes,
  type RecoveryCodesRevealHandoffDto,
  type RecoveryCodesRevealStatusOutcome,
} from "@/features/auth/public/recovery-codes.client";
import { prepareRecoveryCodeRegeneration } from "@/features/auth/public/security";

import { ActionFeedback } from "./account-action-form";
import { useAccountCeremony } from "./account-ceremony-context";
import { AccountNotice } from "./account-frame";
import styles from "./account.module.css";

const RECOVERY_PREPARATION_DEADLINE_MS = 15_000;
const RECOVERY_REVEAL_DEADLINE_MS = 15_000;

type RecoveryCodesState =
  | Readonly<{ state: "idle" }>
  | Readonly<{
      state: "revealed";
      recoveryCodes: readonly Readonly<{ id: string; value: string }>[];
    }>
  | Readonly<{
      state: "outcome_unknown";
      requestId?: string;
      statusResult?: RecoveryCodesRevealStatusOutcome;
    }>
  | Readonly<{
      state:
        | "authentication_required"
        | "session_expired"
        | "fresh_auth_required"
        | "mfa_required"
        | "rate_limited"
        | "unavailable"
        | "error";
      requestId?: string;
    }>;

type RecoveryCeremonyPhase = "idle" | "preparing" | "dispatched" | "revealed" | "outcome_unknown";

type OperationWaitResult<T> =
  | Readonly<{ state: "resolved"; value: T }>
  | Readonly<{ state: "cancelled" | "rejected" | "timed_out" }>;

const RECOVERY_STATUS_PRESENTATION = {
  not_started: {
    detail:
      "The replacement operation has not started. Keep this ceremony closed and contact support before trying again.",
    title: "Replacement not started",
  },
  pending: {
    detail:
      "The replacement operation is still being processed. Do not generate another set while it is pending.",
    title: "Replacement still pending",
  },
  completed_secret_lost: {
    detail:
      "Replacement codes were generated, but this page cannot reveal them again. Previous recovery codes may no longer work.",
    title: "Replacement completed without a retained copy",
  },
  failed: {
    detail:
      "The replacement operation failed. Keep this ceremony closed and contact support before trying again.",
    title: "Replacement failed",
  },
  expired: {
    detail:
      "The operation record expired before a definitive result could be shown. Contact support before trying again.",
    title: "Replacement status expired",
  },
  not_found: {
    detail:
      "No operation status is available for this secure session. Contact support before trying again.",
    title: "Replacement status unavailable",
  },
} satisfies Readonly<
  Record<RecoveryRevealPublicStatus, Readonly<{ title: string; detail: string }>>
>;

function waitForOperation<T>(
  operation: Promise<T>,
  signal: AbortSignal,
  deadlineMs: number,
): Promise<OperationWaitResult<T>> {
  return new Promise((resolve) => {
    let settled = false;
    let deadline: number | undefined;

    const finish = (result: OperationWaitResult<T>) => {
      if (settled) {
        return;
      }
      settled = true;
      if (deadline !== undefined) {
        window.clearTimeout(deadline);
      }
      signal.removeEventListener("abort", cancel);
      resolve(result);
    };
    const cancel = () => finish({ state: "cancelled" });

    if (signal.aborted) {
      finish({ state: "cancelled" });
      return;
    }

    signal.addEventListener("abort", cancel, { once: true });
    deadline = window.setTimeout(() => finish({ state: "timed_out" }), deadlineMs);
    operation.then(
      (value) => finish({ state: "resolved", value }),
      () => finish({ state: "rejected" }),
    );
  });
}

function useRecoveryCodesCeremony() {
  const router = useRouter();
  const {
    beginRecoveryCodesReveal,
    clearRecoveryCodesReveal,
    markRecoveryCodesOutcomeUnknown,
    recoveryCodes,
  } = useAccountCeremony();
  const [state, setState] = useState<RecoveryCodesState>(() =>
    recoveryCodes.state === "clear"
      ? { state: "idle" }
      : {
          requestId: recoveryCodes.requestId,
          state: "outcome_unknown",
        },
  );
  const [preparation, setPreparation] = useState<PrepareRecoveryCodeRegenerationResult | null>(
    null,
  );
  const [visibilityStatus, setVisibilityStatus] = useState("");
  const [isPending, startTransition] = useTransition();
  const [isStatusPending, startStatusTransition] = useTransition();
  const feedbackId = useId();
  const helpId = useId();
  const ceremonyVersion = useRef(0);
  const ceremonyPhase = useRef<RecoveryCeremonyPhase>(
    recoveryCodes.state === "clear" ? "idle" : "outcome_unknown",
  );
  const ceremonyRequestId = useRef<string | undefined>(
    recoveryCodes.state === "clear" ? undefined : recoveryCodes.requestId,
  );
  const ceremonyHandoff = useRef<RecoveryCodesRevealHandoffDto | undefined>(
    recoveryCodes.state === "clear" ? undefined : recoveryCodes.handoff,
  );
  const revealInterrupted = useRef(false);
  const operationController = useRef<AbortController | null>(null);
  const statusController = useRef<AbortController | null>(null);
  const statusVersion = useRef(0);
  const controls = useRef<HTMLDivElement>(null);
  const generateButton = useRef<HTMLButtonElement>(null);
  const revealedControl = useRef<HTMLButtonElement>(null);
  const unknownOutcomeNotice = useRef<HTMLDivElement>(null);
  const restoreFocusAfterBackground = useRef(false);

  const hide = useCallback(
    (announcement: string, restoreFocus: boolean) => {
      ceremonyVersion.current += 1;
      operationController.current?.abort();
      operationController.current = null;
      ceremonyPhase.current = "idle";
      ceremonyRequestId.current = undefined;
      ceremonyHandoff.current = undefined;
      revealInterrupted.current = false;
      clearRecoveryCodesReveal();
      setPreparation(null);
      setState({ state: "idle" });
      setVisibilityStatus(announcement);

      if (restoreFocus && document.visibilityState === "visible") {
        window.requestAnimationFrame(() => generateButton.current?.focus());
      }
    },
    [clearRecoveryCodesReveal],
  );

  const cancelBeforeDispatch = useCallback(
    (announcement: string) => {
      ceremonyVersion.current += 1;
      operationController.current?.abort();
      operationController.current = null;
      ceremonyPhase.current = "idle";
      ceremonyRequestId.current = undefined;
      ceremonyHandoff.current = undefined;
      revealInterrupted.current = false;
      clearRecoveryCodesReveal();
      setPreparation(null);
      setState({ state: "idle" });
      setVisibilityStatus(announcement);
    },
    [clearRecoveryCodesReveal],
  );

  const markOutcomeUnknown = useCallback(
    (requestId = ceremonyRequestId.current, handoff = ceremonyHandoff.current) => {
      ceremonyVersion.current += 1;
      operationController.current?.abort();
      operationController.current = null;
      ceremonyPhase.current = "outcome_unknown";
      revealInterrupted.current = false;
      markRecoveryCodesOutcomeUnknown(requestId, handoff);
      setPreparation(null);
      setState(
        requestId === undefined
          ? { state: "outcome_unknown" }
          : { requestId, state: "outcome_unknown" },
      );
      setVisibilityStatus("");
      if (restoreFocusAfterBackground.current && document.visibilityState === "visible") {
        restoreFocusAfterBackground.current = false;
        window.requestAnimationFrame(() => unknownOutcomeNotice.current?.focus());
      }
    },
    [markRecoveryCodesOutcomeUnknown],
  );

  useEffect(() => {
    const hideCeremony = () => {
      if (ceremonyPhase.current !== "idle" && ceremonyPhase.current !== "outcome_unknown") {
        restoreFocusAfterBackground.current =
          controls.current?.contains(document.activeElement) === true;
        if (ceremonyPhase.current === "dispatched") {
          revealInterrupted.current = true;
          operationController.current?.abort();
        } else if (ceremonyPhase.current === "preparing") {
          cancelBeforeDispatch("Recovery-code generation stopped before replacement began.");
        } else {
          hide("Recovery codes hidden. Generate replacements if they were not saved.", false);
        }
      }
    };
    const hideWhenBackgrounded = () => {
      if (document.visibilityState === "hidden") {
        hideCeremony();
      } else if (restoreFocusAfterBackground.current && ceremonyPhase.current !== "dispatched") {
        restoreFocusAfterBackground.current = false;
        window.requestAnimationFrame(() => {
          if (ceremonyPhase.current === "outcome_unknown") {
            unknownOutcomeNotice.current?.focus();
          } else {
            generateButton.current?.focus();
          }
        });
      }
    };

    window.addEventListener("pagehide", hideCeremony);
    document.addEventListener("visibilitychange", hideWhenBackgrounded);

    return () => {
      if (ceremonyPhase.current === "dispatched") {
        markRecoveryCodesOutcomeUnknown(ceremonyRequestId.current, ceremonyHandoff.current);
      }
      ceremonyVersion.current += 1;
      operationController.current?.abort();
      operationController.current = null;
      statusVersion.current += 1;
      statusController.current?.abort();
      statusController.current = null;
      ceremonyPhase.current = "idle";
      restoreFocusAfterBackground.current = false;
      window.removeEventListener("pagehide", hideCeremony);
      document.removeEventListener("visibilitychange", hideWhenBackgrounded);
    };
  }, [cancelBeforeDispatch, hide, markRecoveryCodesOutcomeUnknown]);

  useEffect(() => {
    if (ceremonyPhase.current === "outcome_unknown" && recoveryCodes.state === "pending") {
      markRecoveryCodesOutcomeUnknown(recoveryCodes.requestId, recoveryCodes.handoff);
    }
  }, [markRecoveryCodesOutcomeUnknown, recoveryCodes]);

  useEffect(() => {
    if (state.state !== "revealed") {
      return undefined;
    }

    if (document.visibilityState !== "visible") {
      let cancelled = false;
      window.queueMicrotask(() => {
        if (cancelled || document.visibilityState === "visible") {
          return;
        }

        restoreFocusAfterBackground.current =
          controls.current?.contains(document.activeElement) === true;
        hide("Recovery codes hidden. Generate replacements if they were not saved.", false);
      });
      return () => {
        cancelled = true;
      };
    }

    const timer = window.setTimeout(
      () => hide("Recovery codes hidden. Generate replacements if they were not saved.", true),
      5 * 60_000,
    );

    return () => window.clearTimeout(timer);
  }, [hide, state]);

  function generate(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (state.state === "outcome_unknown") {
      return;
    }

    setPreparation(null);
    setVisibilityStatus("");
    const version = ceremonyVersion.current + 1;
    ceremonyVersion.current = version;
    ceremonyPhase.current = "preparing";
    ceremonyRequestId.current = undefined;
    ceremonyHandoff.current = undefined;
    revealInterrupted.current = false;
    statusVersion.current += 1;
    statusController.current?.abort();
    statusController.current = null;
    operationController.current?.abort();
    const controller = new AbortController();
    operationController.current = controller;

    startTransition(async () => {
      const preparationResult = await waitForOperation(
        Promise.resolve().then(() => prepareRecoveryCodeRegeneration(undefined)),
        controller.signal,
        RECOVERY_PREPARATION_DEADLINE_MS,
      );

      if (ceremonyVersion.current !== version || preparationResult.state === "cancelled") {
        return;
      }

      if (preparationResult.state !== "resolved") {
        operationController.current = null;
        ceremonyPhase.current = "idle";
        setState({ state: "unavailable" });
        return;
      }

      const handoff: PrepareRecoveryCodeRegenerationResult = preparationResult.value;

      if (document.visibilityState !== "visible") {
        cancelBeforeDispatch("Recovery-code generation stopped before replacement began.");
        return;
      }

      if (handoff.state !== "success") {
        operationController.current = null;
        ceremonyPhase.current = "idle";
        setPreparation(handoff);
        setState({ state: "idle" });
        return;
      }

      const revealHandoff = handoff.data;
      ceremonyPhase.current = "dispatched";
      ceremonyRequestId.current = handoff.requestId;
      ceremonyHandoff.current = revealHandoff;
      beginRecoveryCodesReveal(handoff.requestId, revealHandoff);

      let result: Awaited<ReturnType<typeof revealRecoveryCodes>>;
      try {
        result = await revealRecoveryCodes(revealHandoff, {
          deadlineMilliseconds: RECOVERY_REVEAL_DEADLINE_MS,
          signal: controller.signal,
        });
      } catch {
        if (ceremonyVersion.current === version) {
          markOutcomeUnknown(handoff.requestId, revealHandoff);
        }
        return;
      }

      if (ceremonyVersion.current !== version) {
        return;
      }

      if (result.state === "cancelled_before_dispatch") {
        cancelBeforeDispatch("Recovery-code generation stopped before replacement began.");
        return;
      }

      if (result.state === "outcome_unknown") {
        markOutcomeUnknown(result.requestId ?? handoff.requestId, revealHandoff);
        return;
      }

      if (revealInterrupted.current || document.visibilityState !== "visible") {
        markOutcomeUnknown(handoff.requestId, revealHandoff);
        return;
      }

      operationController.current = null;
      clearRecoveryCodesReveal();

      if (result.state === "revealed") {
        ceremonyPhase.current = "revealed";
        setState({
          recoveryCodes: result.recoveryCodes.map((value, position) => ({
            id: `recovery-code-${version}-${position}`,
            value,
          })),
          state: "revealed",
        });
        setVisibilityStatus("New recovery codes revealed. Previous recovery codes no longer work.");
        window.requestAnimationFrame(() => revealedControl.current?.focus());
        return;
      }

      ceremonyPhase.current = "idle";
      ceremonyRequestId.current = undefined;
      ceremonyHandoff.current = undefined;
      revealInterrupted.current = false;
      setState(
        result.requestId === undefined
          ? { state: result.state }
          : { requestId: result.requestId, state: result.state },
      );
    });
  }

  function checkStatus() {
    if (state.state !== "outcome_unknown" || recoveryCodes.state === "clear") {
      return;
    }

    const handoff = recoveryCodes.handoff;
    const version = statusVersion.current + 1;
    statusVersion.current = version;
    statusController.current?.abort();
    const controller = new AbortController();
    statusController.current = controller;

    startStatusTransition(async () => {
      const result = await readRecoveryCodesRevealStatus(handoff, {
        deadlineMilliseconds: RECOVERY_REVEAL_DEADLINE_MS,
        signal: controller.signal,
      });
      if (statusVersion.current !== version) {
        return;
      }

      statusController.current = null;
      const requestId = "requestId" in result ? result.requestId : state.requestId;
      setState(
        requestId === undefined
          ? { state: "outcome_unknown", statusResult: result }
          : { requestId, state: "outcome_unknown", statusResult: result },
      );
      markRecoveryCodesOutcomeUnknown(requestId, handoff);
    });
  }

  function codesSaved() {
    hide("Recovery codes hidden. The browser has not stored a copy.", true);
    router.refresh();
  }

  const preparationFailure = preparation?.state === "success" ? null : preparation;

  return {
    checkStatus,
    codesSaved,
    controls,
    feedbackId,
    generate,
    generateButton,
    helpId,
    isPending,
    isStatusPending,
    preparationFailure,
    revealedControl,
    state,
    unknownOutcomeNotice,
    visibilityStatus,
  };
}

export function RecoveryCodesControl() {
  const {
    checkStatus,
    codesSaved,
    controls,
    feedbackId,
    generate,
    generateButton,
    helpId,
    isPending,
    isStatusPending,
    preparationFailure,
    revealedControl,
    state,
    unknownOutcomeNotice,
    visibilityStatus,
  } = useRecoveryCodesCeremony();

  if (state.state === "revealed") {
    const copyValue = state.recoveryCodes.map(({ value }) => value).join("\n");

    return (
      <div className={`${styles.secret} ${styles.recoveryCodes}`} ref={controls}>
        <AccountNotice title="Save these replacement codes now" role="alert">
          <p>
            Each code works once. Previous recovery codes no longer work, and this one-time list
            cannot be revealed again.
          </p>
        </AccountNotice>
        <ul className={styles.recoveryCodeList} aria-label="New recovery codes">
          {state.recoveryCodes.map((code) => (
            <li key={code.id}>
              <code translate="no">{code.value}</code>
            </li>
          ))}
        </ul>
        <div className={styles.actionRow}>
          <CopyButton
            copiedLabel="Recovery codes copied. Store them somewhere private."
            errorLabel="The recovery codes could not be copied. Select and copy them manually."
            label="Copy all recovery codes"
            ref={revealedControl}
            value={copyValue}
          />
          <QuietButton onClick={codesSaved} type="button">
            I have saved the codes
          </QuietButton>
        </div>
        <p className={styles.muted}>
          This list is hidden after five minutes or as soon as the page moves to the background.
        </p>
        <VisibilityAnnouncement value={visibilityStatus} />
      </div>
    );
  }

  return (
    <div className={styles.section} ref={controls}>
      <AccountNotice title="Replacing codes is irreversible">
        <p id={helpId}>
          Generating replacements invalidates every previous recovery code. The server requires
          fresh authentication and MFA before the one-time display.
        </p>
      </AccountNotice>
      <form
        aria-describedby={`${helpId} ${feedbackId}`}
        className={styles.form}
        onSubmit={generate}
      >
        <DangerButton
          disabled={state.state === "outcome_unknown"}
          isPending={isPending}
          pendingLabel="Generating replacements…"
          ref={generateButton}
          type="submit"
        >
          Generate replacement codes
        </DangerButton>
      </form>
      <ActionFeedback id={feedbackId} returnPath="/account/security" result={preparationFailure} />
      <RecoveryRevealFailure
        isStatusPending={isStatusPending}
        onCheckStatus={checkStatus}
        state={state}
        unknownOutcomeNotice={unknownOutcomeNotice}
      />
      <VisibilityAnnouncement value={visibilityStatus} />
    </div>
  );
}

function RecoveryRevealFailure({
  isStatusPending,
  onCheckStatus,
  state,
  unknownOutcomeNotice,
}: {
  readonly isStatusPending: boolean;
  readonly onCheckStatus: () => void;
  readonly state: RecoveryCodesState;
  readonly unknownOutcomeNotice: RefObject<HTMLDivElement | null>;
}) {
  if (state.state === "idle" || state.state === "revealed") {
    return null;
  }

  if (state.state === "outcome_unknown") {
    return (
      <div ref={unknownOutcomeNotice} tabIndex={-1}>
        <AccountNotice title="Recovery-code outcome not confirmed" role="alert">
          <p>
            The replacement request may have completed after this page stopped waiting. Previous
            codes may no longer work, and no replacement codes were retained here. Do not generate
            another set until the operation status is confirmed.
          </p>
          <RecoveryRequestReference requestId={state.requestId} />
          <div className={styles.actionRow}>
            <QuietButton
              isPending={isStatusPending}
              onClick={onCheckStatus}
              pendingLabel="Checking status…"
              type="button"
            >
              Check operation status
            </QuietButton>
          </div>
          <p>
            <Link className={styles.textLink} href="/support" prefetch={false}>
              Contact support
            </Link>
          </p>
        </AccountNotice>
        <RecoveryStatusFeedback result={state.statusResult} />
      </div>
    );
  }

  if (state.state === "fresh_auth_required" || state.state === "mfa_required") {
    return (
      <AccountNotice title="Confirm your identity" role="alert">
        <p>
          {state.state === "mfa_required"
            ? "Complete multi-factor authentication, then start a new replacement ceremony."
            : "Sign in again, then start a new replacement ceremony."}
        </p>
        <RecoveryRequestReference requestId={state.requestId} />
        <p>
          <Link
            className={styles.textLink}
            href={
              state.state === "mfa_required"
                ? "/two-factor?returnTo=%2Faccount%2Fsecurity"
                : "/login?returnTo=%2Faccount%2Fsecurity"
            }
            prefetch={false}
          >
            Confirm identity
          </Link>
        </p>
      </AccountNotice>
    );
  }

  if (state.state === "authentication_required" || state.state === "session_expired") {
    return (
      <AccountNotice title="Your secure session ended" role="alert">
        <p>No recovery codes were retained by this page.</p>
        <RecoveryRequestReference requestId={state.requestId} />
        <p>
          <Link
            className={styles.textLink}
            href="/login?returnTo=%2Faccount%2Fsecurity"
            prefetch={false}
          >
            Sign in again
          </Link>
        </p>
      </AccountNotice>
    );
  }

  const detail =
    state.state === "rate_limited"
      ? "Too many recovery requests were made. Wait before starting a new ceremony."
      : "The one-time display did not complete safely. No codes were retained; start a new replacement ceremony when the service is available.";

  return (
    <AccountNotice title="Recovery codes remain hidden" role="alert">
      <p>{detail}</p>
      <RecoveryRequestReference requestId={state.requestId} />
    </AccountNotice>
  );
}

function RecoveryStatusFeedback({
  result,
}: {
  readonly result: RecoveryCodesRevealStatusOutcome | undefined;
}) {
  if (result === undefined) {
    return null;
  }

  if (result.state === "status") {
    return <RecoveryOperationStatus operation={result.operation} requestId={result.requestId} />;
  }

  if (result.state === "authentication_required" || result.state === "session_expired") {
    return (
      <AccountNotice title="Your secure session ended" role="alert">
        <p>Sign in again before checking this operation. Do not start another replacement.</p>
        <RecoveryRequestReference requestId={result.requestId} />
        <p>
          <Link
            className={styles.textLink}
            href="/login?returnTo=%2Faccount%2Fsecurity"
            prefetch={false}
          >
            Sign in again
          </Link>
        </p>
      </AccountNotice>
    );
  }

  if (result.state === "fresh_auth_required" || result.state === "mfa_required") {
    return (
      <AccountNotice title="Confirm your identity" role="alert">
        <p>
          Confirm your identity before checking this operation. Do not start another replacement.
        </p>
        <RecoveryRequestReference requestId={result.requestId} />
        <p>
          <Link
            className={styles.textLink}
            href={
              result.state === "mfa_required"
                ? "/two-factor?returnTo=%2Faccount%2Fsecurity"
                : "/login?returnTo=%2Faccount%2Fsecurity"
            }
            prefetch={false}
          >
            Confirm identity
          </Link>
        </p>
      </AccountNotice>
    );
  }

  const detail =
    result.state === "rate_limited"
      ? "Too many status checks were made. Wait before checking again. Do not start another replacement."
      : result.state === "cancelled"
        ? "The status check stopped without changing the recovery-code operation. Check again when this page is active."
        : "The operation status could not be checked safely. Keep this ceremony closed and try the status check again later.";

  return (
    <AccountNotice title="Operation status not available" role="alert">
      <p>{detail}</p>
      <RecoveryRequestReference requestId={"requestId" in result ? result.requestId : undefined} />
    </AccountNotice>
  );
}

function RecoveryOperationStatus({
  operation,
  requestId,
}: {
  readonly operation: RecoveryRevealOperationStatusDto;
  readonly requestId: string;
}) {
  const presentation = RECOVERY_STATUS_PRESENTATION[operation.status];

  return (
    <AccountNotice title={presentation.title} role="alert">
      <p>{presentation.detail}</p>
      <RecoveryRequestReference requestId={requestId} />
    </AccountNotice>
  );
}

function RecoveryRequestReference({ requestId }: { readonly requestId: string | undefined }) {
  return requestId === undefined ? null : (
    <p>
      Request reference:{" "}
      <span className={styles.requestId} translate="no">
        {requestId}
      </span>
    </p>
  );
}

function VisibilityAnnouncement({ value }: { readonly value: string }) {
  return (
    <p aria-atomic="true" aria-live="polite" className={styles.visuallyHidden}>
      {value}
    </p>
  );
}
