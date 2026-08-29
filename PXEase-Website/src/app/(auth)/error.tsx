"use client";

import { PrimaryButton } from "@/components/ui/Button";
import { SecondaryLinkButton } from "@/components/ui/LinkButton";
import { AuthShell } from "@/components/auth/AuthShell";

import styles from "@/components/auth/auth-forms.module.css";

type AuthErrorBoundaryProps = {
  error: Error & { digest?: string };
  reset: () => void;
};

export default function AuthErrorBoundary({ reset }: AuthErrorBoundaryProps) {
  return (
    <AuthShell
      eyebrow="ACCOUNT / RECOVERY"
      introduction="The secure route stopped before the account action could be completed."
      title="Try that step again"
    >
      <div className={styles.formStack}>
        <p className={styles.notice} role="alert">
          Your details weren’t changed. Try the secure step again, or return to
          sign-in if your session has ended.
        </p>
        <PrimaryButton onClick={reset} type="button">
          Try again
        </PrimaryButton>
        <SecondaryLinkButton href="/login">
          Return to sign-in
        </SecondaryLinkButton>
      </div>
    </AuthShell>
  );
}
