"use client";

import Link from "next/link";
import { useActionState } from "react";

import { CodeField } from "@/components/ui/CodeField";
import {
  verifyRecoveryCode,
  verifyTotp,
} from "@/features/auth/public/two-factor";

import { AuthActionFeedback } from "./AuthActionFeedback";
import { AuthPendingButton } from "./AuthPendingButton";
import styles from "./auth-forms.module.css";
import { useAuthResultNavigation } from "./useAuthResultNavigation";
import { useOfflineAwareAuthView } from "./useOfflineAwareAuthView";

type TwoFactorFormProps = {
  alternateHref: string;
  returnTo: string;
};

export function TotpChallengeForm({
  alternateHref,
  returnTo,
}: TwoFactorFormProps) {
  const [result, action, isPending] = useActionState(verifyTotp, undefined);
  const { onSubmit, view } = useOfflineAwareAuthView(result);
  useAuthResultNavigation(result);

  return (
    <form
      action={action}
      aria-busy={isPending}
      className={styles.form}
      onSubmit={onSubmit}
    >
      <input name="returnTo" type="hidden" value={returnTo} />
      <AuthActionFeedback
        pending={isPending}
        successMessage="Code accepted. Continuing…"
        view={view}
      />
      <CodeField
        error={view.fieldErrors.code}
        hint="Enter the current code from your authenticator app. You can paste it."
        id="code"
        label="Authentication code"
        maxLength={8}
        minLength={6}
        name="code"
        pattern="[0-9 ]{6,8}"
        purpose="one-time-code"
        required
      />
      <AuthPendingButton pendingLabel="Checking code…">
        Continue
      </AuthPendingButton>
      <p className={styles.helper}>
        Can’t use your authenticator?{" "}
        <Link href={alternateHref} prefetch={false}>
          Use a recovery code
        </Link>
        .
      </p>
    </form>
  );
}

export function RecoveryCodeChallengeForm({
  alternateHref,
  returnTo,
}: TwoFactorFormProps) {
  const [result, action, isPending] = useActionState(
    verifyRecoveryCode,
    undefined,
  );
  const { onSubmit, view } = useOfflineAwareAuthView(result);
  useAuthResultNavigation(result);

  return (
    <form
      action={action}
      aria-busy={isPending}
      className={styles.form}
      onSubmit={onSubmit}
    >
      <input name="returnTo" type="hidden" value={returnTo} />
      <AuthActionFeedback
        pending={isPending}
        successMessage="Recovery code accepted. Continuing…"
        view={view}
      />
      <CodeField
        error={view.fieldErrors.recoveryCode}
        hint="Each recovery code works once. Paste one of the codes you saved during setup."
        id="recoveryCode"
        label="Recovery code"
        maxLength={64}
        name="recoveryCode"
        purpose="recovery-code"
        required
      />
      <p className={styles.helper}>
        After a code is accepted, replace your remaining recovery codes from
        account security.
      </p>
      <AuthPendingButton pendingLabel="Checking recovery code…">
        Continue
      </AuthPendingButton>
      <p className={styles.helper}>
        Have your authenticator?{" "}
        <Link href={alternateHref} prefetch={false}>
          Use an authentication code
        </Link>
        .
      </p>
    </form>
  );
}
