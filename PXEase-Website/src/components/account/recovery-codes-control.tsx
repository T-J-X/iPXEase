"use client";

// cspell:words Faccount Fsecurity

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useCallback, useEffect, useId, useRef, useState, useTransition } from "react";
import type { FormEvent } from "react";

import { DangerButton, QuietButton } from "@/components/ui/Button";
import { CopyButton } from "@/components/ui/CopyButton";
import type { PrepareRecoveryCodeRegenerationResult } from "@/features/auth/public/contracts";
import { revealRecoveryCodes } from "@/features/auth/public/recovery-codes.client";
import { prepareRecoveryCodeRegeneration } from "@/features/auth/public/security";

import { ActionFeedback } from "./account-action-form";
import { AccountNotice } from "./account-frame";
import styles from "./account.module.css";

type RecoveryCodesState =
  | Readonly<{ state: "idle" }>
  | Readonly<{
      state: "revealed";
      recoveryCodes: readonly Readonly<{ id: string; value: string }>[];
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

export function RecoveryCodesControl() {
  const router = useRouter();
  const [state, setState] = useState<RecoveryCodesState>({ state: "idle" });
  const [preparation, setPreparation] = useState<PrepareRecoveryCodeRegenerationResult | null>(
    null,
  );
  const [visibilityStatus, setVisibilityStatus] = useState("");
  const [isPending, startTransition] = useTransition();
  const feedbackId = useId();
  const helpId = useId();
  const ceremonyVersion = useRef(0);
  const ceremonyActive = useRef(false);
  const controls = useRef<HTMLDivElement>(null);
  const generateButton = useRef<HTMLButtonElement>(null);
  const revealedControl = useRef<HTMLButtonElement>(null);
  const restoreFocusAfterBackground = useRef(false);

  const hide = useCallback((announcement: string, restoreFocus: boolean) => {
    ceremonyVersion.current += 1;
    ceremonyActive.current = false;
    setPreparation(null);
    setState({ state: "idle" });
    setVisibilityStatus(announcement);

    if (restoreFocus && document.visibilityState === "visible") {
      window.requestAnimationFrame(() => generateButton.current?.focus());
    }
  }, []);

  useEffect(() => {
    const hideCeremony = () => {
      if (ceremonyActive.current) {
        restoreFocusAfterBackground.current =
          controls.current?.contains(document.activeElement) === true;
        hide("Recovery codes hidden. Generate replacements if they were not saved.", false);
      }
    };
    const hideWhenBackgrounded = () => {
      if (document.visibilityState === "hidden") {
        hideCeremony();
      } else if (restoreFocusAfterBackground.current) {
        restoreFocusAfterBackground.current = false;
        window.requestAnimationFrame(() => generateButton.current?.focus());
      }
    };

    window.addEventListener("pagehide", hideCeremony);
    document.addEventListener("visibilitychange", hideWhenBackgrounded);

    return () => {
      ceremonyVersion.current += 1;
      ceremonyActive.current = false;
      restoreFocusAfterBackground.current = false;
      window.removeEventListener("pagehide", hideCeremony);
      document.removeEventListener("visibilitychange", hideWhenBackgrounded);
    };
  }, [hide]);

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
    setPreparation(null);
    setVisibilityStatus("");
    const version = ceremonyVersion.current + 1;
    ceremonyVersion.current = version;
    ceremonyActive.current = true;

    startTransition(async () => {
      let handoff: PrepareRecoveryCodeRegenerationResult;
      try {
        handoff = await prepareRecoveryCodeRegeneration(undefined);
      } catch {
        if (ceremonyVersion.current !== version) {
          return;
        }
        ceremonyActive.current = false;
        setState({ state: "unavailable" });
        return;
      }

      if (ceremonyVersion.current !== version || document.visibilityState !== "visible") {
        return;
      }

      if (handoff.state !== "success") {
        ceremonyActive.current = false;
        setPreparation(handoff);
        setState({ state: "idle" });
        return;
      }

      let result: Awaited<ReturnType<typeof revealRecoveryCodes>>;
      try {
        result = await revealRecoveryCodes(handoff.data);
      } catch {
        if (ceremonyVersion.current !== version) {
          return;
        }
        ceremonyActive.current = false;
        setState({ state: "unavailable" });
        return;
      }

      if (ceremonyVersion.current !== version || document.visibilityState !== "visible") {
        return;
      }

      if (result.state === "revealed") {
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

      ceremonyActive.current = false;
      setState(
        result.requestId === undefined
          ? { state: result.state }
          : { requestId: result.requestId, state: result.state },
      );
    });
  }

  function codesSaved() {
    hide("Recovery codes hidden. The browser has not stored a copy.", true);
    router.refresh();
  }

  const preparationFailure = preparation?.state === "success" ? null : preparation;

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
          isPending={isPending}
          pendingLabel="Generating replacements…"
          ref={generateButton}
          type="submit"
        >
          Generate replacement codes
        </DangerButton>
      </form>
      <ActionFeedback id={feedbackId} returnPath="/account/security" result={preparationFailure} />
      <RecoveryRevealFailure state={state} />
      <VisibilityAnnouncement value={visibilityStatus} />
    </div>
  );
}

function RecoveryRevealFailure({ state }: { readonly state: RecoveryCodesState }) {
  if (state.state === "idle" || state.state === "revealed") {
    return null;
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
