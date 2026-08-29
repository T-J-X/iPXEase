import Link from "next/link";

import { AuthShell } from "@/components/auth/AuthShell";
import { PasswordLoginForm } from "@/components/auth/EmailPasswordForms";
import { PasskeySignIn } from "@/components/auth/PasskeySignIn";
import {
  authPathWithReturnTo,
  authReturnPath,
  type AuthRouteSearchParams,
} from "@/components/auth/auth-route";

import styles from "@/components/auth/auth-forms.module.css";

export default async function LoginPage({
  searchParams,
}: {
  searchParams: AuthRouteSearchParams;
}) {
  const returnTo = authReturnPath(await searchParams);
  const forgotPasswordHref = authPathWithReturnTo("/forgot-password", returnTo);
  const registerHref = authPathWithReturnTo("/register", returnTo);

  return (
    <AuthShell
      eyebrow="ACCOUNT / SIGN IN"
      footer={
        <p>
          New to IPXEase?{" "}
          <Link href={registerHref} prefetch={false}>
            Create an account
          </Link>
          .
        </p>
      }
      introduction="Use a passkey when this device offers one, or continue with your email and password."
      title="Sign in calmly"
    >
      <PasskeySignIn returnTo={returnTo} />
      <div className={styles.divider}>or use a password</div>
      <PasswordLoginForm
        forgotPasswordHref={forgotPasswordHref}
        returnTo={returnTo}
      />
      <noscript>
        <p className={styles.helper}>
          Passkeys need browser scripting. Password sign-in above continues to
          work without it.
        </p>
      </noscript>
    </AuthShell>
  );
}
