"use client";

import {
  useActionState,
  useCallback,
  useEffect,
  useRef,
  useState,
} from "react";

import { PrimaryButton } from "@/components/ui/Button";
import { Checkbox } from "@/components/ui/Checkbox";
import { CopyButton } from "@/components/ui/CopyButton";
import { SecondaryLinkButton } from "@/components/ui/LinkButton";
import {
  isExactHandoff,
  revealRecoveryCodes,
  type RecoveryCodesRevealHandoffDto,
} from "@/features/auth/public/recovery-codes.client";
import { confirmRecoveryCodesSaved } from "@/features/auth/public/two-factor";

import { AuthActionFeedback } from "./AuthActionFeedback";
import { AuthPendingButton } from "./AuthPendingButton";
import {
  normaliseAuthActionResult,
  type AuthActionView,
} from "./auth-action-view";
import { readRecoveryCodes } from "./auth-enrolment-material";
import styles from "./auth-forms.module.css";
import { readAuthSuccessData } from "./auth-result-data";
import { useOfflineAwareAuthView } from "./useOfflineAwareAuthView";

type RecoveryRevealState =
  | Readonly<{ state: "ready" | "pending" | "cleared" }>
  | Readonly<{
      state: "error";
      view: AuthActionView;
    }>
  | Readonly<{
      state: "revealed";
      recoveryCodes: readonly string[];
    }>;

const unknownRevealView: AuthActionView = {
  status: "error",
  problem: "unknown",
  fieldErrors: {},
};

export function readTotpRecoveryHandoff(
  value: unknown,
): RecoveryCodesRevealHandoffDto | undefined {
  const data = readAuthSuccessData(value);
  return data?.purpose === "totp_enrolment" && isExactHandoff(data)
    ? data
    : undefined;
}

export function RecoveryCodeRevealHandoff({
  handoff,
}: {
  handoff: RecoveryCodesRevealHandoffDto;
}) {
  const attemptStarted = useRef(false);
  const [revealState, setRevealState] = useState<RecoveryRevealState>({
    state: "ready",
  });
  const clearRecoveryCodes = useCallback(() => {
    setRevealState({ state: "cleared" });
  }, []);

  async function handleReveal() {
    if (attemptStarted.current) {
      return;
    }

    attemptStarted.current = true;
    setRevealState({ state: "pending" });

    try {
      const outcome = await revealRecoveryCodes(handoff);
      const recoveryCodes = readRecoveryCodes(outcome);

      if (recoveryCodes) {
        setRevealState({ state: "revealed", recoveryCodes });
        return;
      }

      const view = normaliseAuthActionResult(outcome);
      setRevealState({
        state: "error",
        view:
          view.status === "success" || view.status === "idle"
            ? unknownRevealView
            : view,
      });
    } catch {
      setRevealState({
        state: "error",
        view: {
          status: "error",
          problem: "unavailable",
          fieldErrors: {},
        },
      });
    }
  }

  if (revealState.state === "revealed") {
    return (
      <RecoveryCodeReveal
        onClear={clearRecoveryCodes}
        recoveryCodes={revealState.recoveryCodes}
      />
    );
  }

  if (revealState.state === "error") {
    return (
      <section
        className={styles.formStack}
        aria-labelledby="reveal-error-title"
      >
        <h2 className={styles.sectionTitle} id="reveal-error-title">
          Recovery codes weren’t displayed
        </h2>
        <AuthActionFeedback
          successMessage="Recovery codes revealed."
          view={revealState.view}
        />
        <p className={styles.helper}>
          The one-time request won’t be retried because it may have reached the
          server. Open account security to replace the recovery codes safely.
        </p>
        <SecondaryLinkButton href="/account/security">
          Open account security
        </SecondaryLinkButton>
      </section>
    );
  }

  if (revealState.state === "cleared") {
    return (
      <section
        className={styles.formStack}
        aria-labelledby="reveal-cleared-title"
      >
        <div className={styles.notice} role="status">
          <h2 className={styles.sectionTitle} id="reveal-cleared-title">
            Recovery codes are no longer displayed
          </h2>
          <p>
            Open account security to replace them if you didn’t save the full
            set.
          </p>
        </div>
        <SecondaryLinkButton href="/account/security">
          Open account security
        </SecondaryLinkButton>
      </section>
    );
  }

  return (
    <section className={styles.formStack} aria-labelledby="reveal-codes-title">
      <div>
        <h2 className={styles.sectionTitle} id="reveal-codes-title">
          Reveal your recovery codes
        </h2>
        <p className={styles.supportingCopy}>
          Your authenticator is verified. Recovery codes are delivered in one
          private response and can’t be requested twice from this setup step.
        </p>
      </div>
      <PrimaryButton
        isPending={revealState.state === "pending"}
        onClick={handleReveal}
        pendingLabel="Revealing recovery codes…"
        type="button"
      >
        Reveal recovery codes
      </PrimaryButton>
    </section>
  );
}

function RecoveryCodeReveal({
  onClear,
  recoveryCodes,
}: {
  onClear: () => void;
  recoveryCodes: readonly string[];
}) {
  const [result, action, isPending] = useActionState(
    confirmRecoveryCodesSaved,
    undefined,
  );
  const { onSubmit, view } = useOfflineAwareAuthView(result);

  useEffect(() => {
    window.addEventListener("pagehide", onClear);

    return () => {
      window.removeEventListener("pagehide", onClear);
    };
  }, [onClear]);

  useEffect(() => {
    if (view.status === "success") {
      onClear();
      window.location.replace("/account/security");
    }
  }, [onClear, view.status]);

  return (
    <section
      aria-labelledby="recovery-codes-title"
      className={styles.formStack}
    >
      <div>
        <h2 className={styles.sectionTitle} id="recovery-codes-title">
          Save your recovery codes now
        </h2>
        <p className={styles.supportingCopy}>
          Each code works once if your authenticator is unavailable. These codes
          won’t be shown again after you leave this step.
        </p>
      </div>
      <ul className={styles.recoveryCodes} id="recovery-code-list">
        {recoveryCodes.map((code) => (
          <li key={code}>
            <code>{code}</code>
          </li>
        ))}
      </ul>
      <CopyButton
        label="Copy all recovery codes"
        value={recoveryCodes.join("\n")}
      />
      <form
        action={action}
        aria-busy={isPending}
        className={styles.form}
        onSubmit={onSubmit}
      >
        <AuthActionFeedback
          pending={isPending}
          successMessage="Recovery codes confirmed. Returning to account security…"
          view={view}
        />
        <Checkbox
          error={view.fieldErrors.savedRecoveryCodes}
          id="savedRecoveryCodes"
          label="I saved these recovery codes somewhere secure."
          name="savedRecoveryCodes"
          required
          value="confirmed"
        />
        <AuthPendingButton pendingLabel="Finishing setup…">
          Finish setup
        </AuthPendingButton>
      </form>
    </section>
  );
}
