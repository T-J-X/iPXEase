"use client";

// cspell:words webauthn

import Link from "next/link";
import { useActionState } from "react";

import { Checkbox } from "@/components/ui/Checkbox";
import { TextField } from "@/components/ui/Field";
import { PasswordField } from "@/components/ui/PasswordField";
import {
  registerWithPassword,
  requestPasswordReset,
  resendVerificationEmail,
  resetPassword,
  signInWithPassword,
} from "@/features/auth/public/email-password";

import { AuthActionFeedback } from "./AuthActionFeedback";
import { AuthPendingButton } from "./AuthPendingButton";
import styles from "./auth-forms.module.css";
import { useAuthResultNavigation } from "./useAuthResultNavigation";
import { useOfflineAwareAuthView } from "./useOfflineAwareAuthView";

type ReturnPathProps = {
  returnTo: string;
};

export function RegisterForm({ returnTo }: ReturnPathProps) {
  const [result, action, isPending] = useActionState(
    registerWithPassword,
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
        successMessage="If this registration can continue, we’ve sent the next step to that email address."
        view={view}
      />
      <TextField
        autoComplete="name"
        error={view.fieldErrors.name}
        id="name"
        label="Name"
        maxLength={100}
        name="name"
        required
      />
      <TextField
        autoCapitalize="none"
        autoComplete="username"
        error={view.fieldErrors.email}
        id="email"
        inputMode="email"
        label="Email address"
        maxLength={254}
        name="email"
        required
        spellCheck={false}
        type="email"
      />
      <PasswordField
        error={view.fieldErrors.password}
        hint="Use 12 or more characters. Spaces and password-manager generated passwords are welcome."
        id="password"
        label="Password"
        maxLength={256}
        minLength={12}
        name="password"
        purpose="new"
        required
      />
      <PasswordField
        error={view.fieldErrors.confirmPassword}
        id="confirmPassword"
        label="Confirm password"
        maxLength={256}
        minLength={12}
        name="confirmPassword"
        purpose="new"
        required
      />
      <Checkbox
        error={view.fieldErrors.acceptTerms}
        hint={
          <>
            Read the <Link href="/legal/terms">website terms</Link> and{" "}
            <Link href="/legal/privacy">privacy notice</Link>.
          </>
        }
        id="acceptTerms"
        label="I agree to the terms and privacy notice."
        name="acceptTerms"
        required
        value="accepted"
      />
      <AuthPendingButton pendingLabel="Creating account…">
        Create account
      </AuthPendingButton>
    </form>
  );
}

type PasswordLoginFormProps = ReturnPathProps & {
  forgotPasswordHref: string;
};

export function PasswordLoginForm({
  forgotPasswordHref,
  returnTo,
}: PasswordLoginFormProps) {
  const [result, action, isPending] = useActionState(
    signInWithPassword,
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
        successMessage="Signed in. Continuing to your account…"
        view={view}
      />
      <TextField
        autoCapitalize="none"
        autoComplete="username webauthn"
        error={view.fieldErrors.email}
        id="email"
        inputMode="email"
        label="Email address"
        maxLength={254}
        name="email"
        required
        spellCheck={false}
        type="email"
      />
      <PasswordField
        error={view.fieldErrors.password}
        id="password"
        label="Password"
        maxLength={256}
        name="password"
        purpose="current"
        required
      />
      <AuthPendingButton appearance="secondary" pendingLabel="Signing in…">
        Sign in with password
      </AuthPendingButton>
      <p className={styles.helper}>
        <Link href={forgotPasswordHref} prefetch={false}>
          Forgot your password?
        </Link>
      </p>
    </form>
  );
}

export function ForgotPasswordForm({ returnTo }: ReturnPathProps) {
  const [result, action, isPending] = useActionState(
    requestPasswordReset,
    undefined,
  );
  const { onSubmit, view } = useOfflineAwareAuthView(result);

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
        successMessage="If an account can use that address, we’ve sent password recovery instructions."
        view={view}
      />
      <TextField
        autoCapitalize="none"
        autoComplete="email"
        error={view.fieldErrors.email}
        id="email"
        inputMode="email"
        label="Email address"
        maxLength={254}
        name="email"
        required
        spellCheck={false}
        type="email"
      />
      <AuthPendingButton pendingLabel="Sending instructions…">
        Send recovery instructions
      </AuthPendingButton>
    </form>
  );
}

export function ResendVerificationForm() {
  const [result, action, isPending] = useActionState(
    resendVerificationEmail,
    undefined,
  );
  const { onSubmit, view } = useOfflineAwareAuthView(result);

  return (
    <form
      action={action}
      aria-busy={isPending}
      className={styles.form}
      onSubmit={onSubmit}
    >
      <AuthActionFeedback
        pending={isPending}
        successMessage="If that address can receive a verification message, we’ve sent one."
        view={view}
      />
      <TextField
        autoCapitalize="none"
        autoComplete="email"
        error={view.fieldErrors.email}
        id="email"
        inputMode="email"
        label="Email address"
        maxLength={254}
        name="email"
        required
        spellCheck={false}
        type="email"
      />
      <AuthPendingButton pendingLabel="Sending verification…">
        Send another verification email
      </AuthPendingButton>
    </form>
  );
}

export function ResetPasswordForm({ returnTo }: ReturnPathProps) {
  const [result, action, isPending] = useActionState(resetPassword, undefined);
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
        successMessage="Your password was changed and other sessions were ended. Sign in with the new password."
        view={view}
      />
      <PasswordField
        error={view.fieldErrors.password}
        hint="Use 12 or more characters and a password you don’t use elsewhere."
        id="password"
        label="New password"
        maxLength={256}
        minLength={12}
        name="password"
        purpose="new"
        required
      />
      <PasswordField
        error={view.fieldErrors.confirmPassword}
        id="confirmPassword"
        label="Confirm new password"
        maxLength={256}
        minLength={12}
        name="confirmPassword"
        purpose="new"
        required
      />
      <AuthPendingButton pendingLabel="Changing password…">
        Change password
      </AuthPendingButton>
    </form>
  );
}
