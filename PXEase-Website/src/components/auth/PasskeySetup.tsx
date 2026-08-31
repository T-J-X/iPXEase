"use client";

import { useState, useSyncExternalStore, type FormEvent } from "react";

import { PrimaryButton } from "@/components/ui/Button";
import { TextField } from "@/components/ui/Field";
import { createPasskey } from "@/features/auth/public/passkeys.client";

import { AuthActionFeedback } from "./AuthActionFeedback";
import { normaliseAuthActionResult, type AuthActionView } from "./auth-action-view";
import styles from "./auth-forms.module.css";
import { readAuthNavigationPath } from "./auth-result-data";

const idleView: AuthActionView = {
  status: "idle",
  problem: "none",
  fieldErrors: {},
};

function subscribeToPasskeyCapability() {
  return () => undefined;
}

function readPasskeyCapability() {
  return window.isSecureContext && "PublicKeyCredential" in window;
}

function readServerPasskeyCapability() {
  return false;
}

export function PasskeySetup() {
  const isAvailable = useSyncExternalStore(
    subscribeToPasskeyCapability,
    readPasskeyCapability,
    readServerPasskeyCapability,
  );
  const [isPending, setIsPending] = useState(false);
  const [view, setView] = useState<AuthActionView>(idleView);

  async function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const formData = new FormData(event.currentTarget);
    const name = formData.get("name");

    if (typeof name !== "string" || name.trim().length === 0) {
      setView({
        status: "error",
        problem: "validation",
        fieldErrors: { name: "Give this passkey a recognisable name." },
      });
      return;
    }

    setIsPending(true);
    setView(idleView);

    try {
      const result = await createPasskey({ name: name.trim() });
      const nextView = normaliseAuthActionResult(result);
      const navigationPath = readAuthNavigationPath(result);

      if (nextView.status === "success" && navigationPath) {
        setView(nextView);
        window.location.replace(navigationPath);
      } else if (nextView.status === "success") {
        setView({
          status: "error",
          problem: "unknown",
          fieldErrors: {},
        });
      } else {
        setView(nextView);
      }
    } catch {
      setView({
        status: "error",
        problem: navigator.onLine ? "unknown" : "offline",
        fieldErrors: {},
      });
    } finally {
      setIsPending(false);
    }
  }

  return (
    <form
      aria-busy={isPending}
      className={styles.form}
      onSubmit={(event) => {
        void handleSubmit(event);
      }}
    >
      <AuthActionFeedback
        pending={isPending}
        successMessage="Passkey added. Returning to account security…"
        view={view}
      />
      <TextField
        autoComplete="off"
        error={view.fieldErrors.name}
        hint="For example, “MacBook Touch ID” or “USB security key”."
        id="name"
        label="Passkey name"
        maxLength={80}
        name="name"
        required
      />
      <PrimaryButton
        disabled={!isAvailable}
        isPending={isPending}
        pendingLabel="Waiting for passkey…"
        type="submit"
      >
        Add passkey
      </PrimaryButton>
      {!isAvailable ? (
        <p className={styles.helper} aria-live="polite">
          This browser context can’t create a passkey. You can return to account security and keep
          using your current sign-in method.
        </p>
      ) : null}
    </form>
  );
}
