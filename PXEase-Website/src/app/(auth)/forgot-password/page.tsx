import Link from "next/link";

import { AuthShell } from "@/components/auth/AuthShell";
import { ForgotPasswordForm } from "@/components/auth/EmailPasswordForms";
import {
  authPathWithReturnTo,
  authReturnPath,
  type AuthRouteSearchParams,
} from "@/components/auth/auth-route";

export default async function ForgotPasswordPage({
  searchParams,
}: {
  searchParams: AuthRouteSearchParams;
}) {
  const returnTo = authReturnPath(await searchParams);
  const loginHref = authPathWithReturnTo("/login", returnTo);

  return (
    <AuthShell
      eyebrow="ACCOUNT / RECOVERY"
      footer={
        <p>
          Remembered your password?{" "}
          <Link href={loginHref} prefetch={false}>
            Return to sign-in
          </Link>
          .
        </p>
      }
      introduction="Enter your email address. The response is deliberately the same whether or not an account can use it."
      title="Recover password access"
    >
      <ForgotPasswordForm returnTo={returnTo} />
    </AuthShell>
  );
}
