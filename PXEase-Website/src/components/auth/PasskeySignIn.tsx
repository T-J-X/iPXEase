"use client";

import { useRouter } from "next/navigation";
import { useEffect, useRef, useState } from "react";

import { PrimaryButton } from "@/components/ui/Button";
import {
  isConditionalPasskeyAvailable,
  signInWithPasskey,
} from "@/features/auth/public/passkeys.client";

import { AuthActionFeedback } from "./AuthActionFeedback";
import {
  normaliseAuthActionResult,
  type AuthActionView,
} from "./auth-action-view";
import styles from "./auth-forms.module.css";
import { readAuthNavigationPath } from "./auth-result-data";

type PasskeySignInProps = {
  returnTo: string;
};

type Availability = "checking" | "available" | "unavailable";

const idleView: AuthActionView = {
  status: "idle",
  problem: "none",
  fieldErrors: {},
};

export function PasskeySignIn({ returnTo }: PasskeySignInProps) {
  const router = useRouter();
  const explicitAttemptStarted = useRef(false);
  const [availability, setAvailability] = useState<Availability>("checking");
  const [isPending, setIsPending] = useState(false);
  const [view, setView] = useState<AuthActionView>(idleView);

  useEffect(() => {
    let isCurrent = true;

    async function offerConditionalSignIn() {
      const hasPasskeyApi =
        window.isSecureContext && "PublicKeyCredential" in window;
      if (!hasPasskeyApi) {
        if (isCurrent) {
          setAvailability("unavailable");
        }
        return;
      }

      setAvailability("available");

      try {
        const conditionalAvailable = await isConditionalPasskeyAvailable();
        if (!isCurrent) {
          return;
        }

        if (!conditionalAvailable) {
          return;
        }

        const result = await signInWithPasskey({
          mediation: "conditional",
          returnTo,
        });

        if (!isCurrent || explicitAttemptStarted.current) {
          return;
        }

        const nextView = normaliseAuthActionResult(result);
        const navigationPath = readAuthNavigationPath(result);
        if (nextView.status === "success" && navigationPath) {
          router.replace(navigationPath);
        }
      } catch {
        // Conditional mediation is an enhancement. The explicit button stays.
      }
    }

    void offerConditionalSignIn();

    return () => {
      isCurrent = false;
    };
  }, [returnTo, router]);

  async function handleExplicitSignIn() {
    explicitAttemptStarted.current = true;
    setIsPending(true);
    setView(idleView);

    if (!navigator.onLine) {
      setView({
        status: "error",
        problem: "offline",
        fieldErrors: {},
      });
      setIsPending(false);
      return;
    }

    try {
      const result = await signInWithPasskey({
        mediation: "required",
        returnTo,
      });
      const nextView = normaliseAuthActionResult(result);
      const navigationPath = readAuthNavigationPath(result);

      if (nextView.status === "success" && navigationPath) {
        setView(nextView);
        router.replace(navigationPath);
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
        problem: "unknown",
        fieldErrors: {},
      });
    } finally {
      setIsPending(false);
    }
  }

  return (
    <section className={styles.actionStack} aria-labelledby="passkey-title">
      <div>
        <h2 className={styles.sectionTitle} id="passkey-title">
          Passkey
        </h2>
        <p className={styles.helper}>
          Use your device unlock, Touch ID, or a security key. IPXEase never
          sees your biometric information.
        </p>
      </div>
      <AuthActionFeedback
        pending={isPending}
        successMessage="Signed in. Continuing to your account…"
        view={view}
      />
      <PrimaryButton
        disabled={availability !== "available"}
        isPending={isPending}
        onClick={handleExplicitSignIn}
        pendingLabel="Waiting for passkey…"
        type="button"
      >
        {availability === "checking"
          ? "Checking for passkeys…"
          : "Continue with a passkey"}
      </PrimaryButton>
      {availability === "unavailable" ? (
        <p className={styles.helper} role="status">
          Passkeys aren’t available in this browser context. Password sign-in
          still works below.
        </p>
      ) : null}
    </section>
  );
}
