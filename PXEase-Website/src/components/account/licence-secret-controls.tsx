"use client";

// cspell:words Faccount Flicence remask

import Link from "next/link";
import { useCallback, useEffect, useId, useRef, useState, useTransition } from "react";
import type { FormEvent } from "react";

import { PrimaryButton, QuietButton } from "@/components/ui/Button";
import { CopyButton } from "@/components/ui/CopyButton";

import styles from "./account.module.css";
import { requestReveal, type LicenceRevealState } from "./licence-secret-transport";

export type { LicenceRevealState } from "./licence-secret-transport";

type RevealFailureState = Extract<
  LicenceRevealState,
  Readonly<{ status: "failure" }>
>["failureState"];

const REVEAL_FAILURE_MESSAGES: Readonly<
  Record<
    Exclude<
      RevealFailureState,
      "authentication_required" | "fresh_auth_required" | "mfa_required" | "session_expired"
    >,
    string
  >
> = {
  access_denied: "The licence key is unavailable to this account. No secret was returned.",
  conflict: "The licence changed before the reveal completed. Refresh and try again.",
  error: "The secure reveal service is temporarily unavailable. The key remains hidden.",
  rate_limited: "Too many reveal requests were made. Wait before trying again.",
  validation_error: "The reveal request was rejected safely. Refresh before trying again.",
};

export interface LicenceSecretControlsProps {
  readonly maskedKey: string;
}

export function LicenceSecretControls({ maskedKey }: LicenceSecretControlsProps) {
  const [state, setState] = useState<LicenceRevealState>({ status: "idle" });
  const [visibilityStatus, setVisibilityStatus] = useState("");
  const [isPending, startTransition] = useTransition();
  const feedbackId = useId();
  const secretId = useId();
  const activeRequest = useRef<AbortController | null>(null);
  const ceremonyVersion = useRef(0);
  const ceremonyActive = useRef(false);
  const controls = useRef<HTMLDivElement>(null);
  const revealButton = useRef<HTMLButtonElement>(null);
  const revealedControl = useRef<HTMLButtonElement>(null);
  const restoreFocusAfterBackground = useRef(false);

  const remask = useCallback((announcement: string, restoreFocus: boolean) => {
    ceremonyVersion.current += 1;
    ceremonyActive.current = false;
    activeRequest.current?.abort();
    activeRequest.current = null;
    setState({ status: "idle" });
    setVisibilityStatus(announcement);

    if (restoreFocus && document.visibilityState === "visible") {
      window.requestAnimationFrame(() => revealButton.current?.focus());
    }
  }, []);

  useEffect(() => {
    const hideCeremony = () => {
      if (ceremonyActive.current) {
        restoreFocusAfterBackground.current =
          controls.current?.contains(document.activeElement) === true;
        remask("Full licence key hidden.", false);
      }
    };
    const hideWhenBackgrounded = () => {
      if (document.visibilityState === "hidden") {
        hideCeremony();
      } else if (restoreFocusAfterBackground.current) {
        restoreFocusAfterBackground.current = false;
        window.requestAnimationFrame(() => revealButton.current?.focus());
      }
    };

    window.addEventListener("pagehide", hideCeremony);
    document.addEventListener("visibilitychange", hideWhenBackgrounded);

    return () => {
      ceremonyVersion.current += 1;
      ceremonyActive.current = false;
      restoreFocusAfterBackground.current = false;
      activeRequest.current?.abort();
      activeRequest.current = null;
      window.removeEventListener("pagehide", hideCeremony);
      document.removeEventListener("visibilitychange", hideWhenBackgrounded);
    };
  }, [remask]);

  useEffect(() => {
    if (state.status !== "revealed") {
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
        remask("Full licence key hidden.", false);
      });
      return () => {
        cancelled = true;
      };
    }

    const remaining = new Date(state.displayUntil).getTime() - Date.now();
    const timer = window.setTimeout(
      () => remask("Full licence key hidden.", true),
      Math.max(0, remaining),
    );

    return () => window.clearTimeout(timer);
  }, [remask, state]);

  function reveal(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setVisibilityStatus("");
    activeRequest.current?.abort();
    const request = new AbortController();
    const version = ceremonyVersion.current + 1;
    ceremonyVersion.current = version;
    ceremonyActive.current = true;
    activeRequest.current = request;

    startTransition(async () => {
      const nextState = await requestReveal(request.signal);
      if (
        request.signal.aborted ||
        ceremonyVersion.current !== version ||
        document.visibilityState !== "visible"
      ) {
        return;
      }

      activeRequest.current = null;
      ceremonyActive.current = nextState.status === "revealed";
      setState(nextState);
      if (nextState.status === "revealed") {
        window.requestAnimationFrame(() => revealedControl.current?.focus());
      }
    });
  }

  function hideSecret() {
    // Remove the revealed value from W14 client state and the DOM immediately.
    remask("Full licence key hidden.", true);
  }

  const revealedValue = state.status === "revealed" ? state.value : null;

  return (
    <div className={styles.secret} ref={controls}>
      <div>
        <p className={styles.fieldLabel}>Licence key</p>
        <code className={styles.secretValue} translate="no">
          {revealedValue ?? maskedKey}
        </code>
      </div>

      <p className={styles.muted} id={secretId}>
        A full licence key grants product access. Reveal or copy it only where it cannot be observed
        or recorded. It is hidden again after 60 seconds or when this page moves to the background.
      </p>

      {revealedValue === null ? (
        <form
          aria-describedby={`${secretId} ${feedbackId}`}
          className={styles.form}
          onSubmit={reveal}
        >
          <PrimaryButton
            isPending={isPending}
            pendingLabel="Confirming…"
            ref={revealButton}
            type="submit"
          >
            Reveal full key
          </PrimaryButton>
        </form>
      ) : (
        <div className={styles.actionRow}>
          <CopyButton
            copiedLabel="Full licence key copied. Keep it private."
            errorLabel="The key could not be copied. Select it and copy manually."
            label="Copy full key"
            ref={revealedControl}
            value={revealedValue}
          />
          <QuietButton onClick={hideSecret} type="button">
            Hide full key
          </QuietButton>
        </div>
      )}

      <LicenceRevealFeedback id={feedbackId} state={state} />
      <p aria-atomic="true" aria-live="polite" className={styles.visuallyHidden}>
        {visibilityStatus}
      </p>
    </div>
  );
}

function LicenceRevealFeedback({
  id,
  state,
}: {
  readonly id: string;
  readonly state: LicenceRevealState;
}) {
  switch (state.status) {
    case "idle":
      return <p className={styles.visuallyHidden} id={id} aria-live="polite" />;
    case "revealed":
      return (
        <p className={styles.visuallyHidden} id={id} aria-live="polite">
          Full licence key revealed. Treat it like a password.
        </p>
      );
    case "failure":
      return <RevealFailureFeedback id={id} state={state} />;
    case "error":
      return (
        <p className={styles.notice} id={id} role="alert">
          The secure reveal request did not complete safely. The key remains hidden; you can retry.
        </p>
      );
    default:
      return unreachable(state);
  }
}

function unreachable(value: never): never {
  throw new Error(`Unsupported licence reveal state: ${String(value)}`);
}

function RevealFailureFeedback({
  id,
  state,
}: {
  readonly id: string;
  readonly state: Extract<LicenceRevealState, { status: "failure" }>;
}) {
  if (state.failureState === "fresh_auth_required" || state.failureState === "mfa_required") {
    return (
      <div aria-atomic="true" aria-live="polite" className={styles.notice} id={id}>
        <p>
          {state.failureState === "mfa_required"
            ? "Complete multi-factor authentication before revealing the key."
            : "Authenticate again before revealing the key."}
        </p>
        <RequestReference requestId={state.requestId} />
        <Link
          className={styles.textLink}
          href={
            state.failureState === "mfa_required"
              ? "/two-factor?returnTo=%2Faccount%2Flicence"
              : "/login?returnTo=%2Faccount%2Flicence"
          }
          prefetch={false}
        >
          Confirm identity
        </Link>
      </div>
    );
  }

  if (
    state.failureState === "authentication_required" ||
    state.failureState === "session_expired"
  ) {
    return (
      <div className={styles.notice} id={id} role="alert" aria-atomic="true">
        <p>Your secure session ended. The key remains hidden.</p>
        <RequestReference requestId={state.requestId} />
        <Link
          className={styles.textLink}
          href="/login?returnTo=%2Faccount%2Flicence"
          prefetch={false}
        >
          Sign in again
        </Link>
      </div>
    );
  }

  return (
    <div className={styles.notice} id={id} role="alert" aria-atomic="true">
      <p>{REVEAL_FAILURE_MESSAGES[state.failureState]}</p>
      <RequestReference requestId={state.requestId} />
    </div>
  );
}

function RequestReference({ requestId }: { readonly requestId: string }) {
  return (
    <p>
      Request reference:{" "}
      <span className={styles.requestId} translate="no">
        {requestId}
      </span>
    </p>
  );
}
