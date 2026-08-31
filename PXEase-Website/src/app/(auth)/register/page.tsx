import Link from "next/link";

import { AuthShell } from "@/components/auth/AuthShell";
import { RegisterForm } from "@/components/auth/EmailPasswordForms";
import {
  authPathWithReturnTo,
  authReturnPath,
  type AuthRouteSearchParams,
} from "@/components/auth/auth-route";

export default async function RegisterPage({
  searchParams,
}: {
  searchParams: AuthRouteSearchParams;
}) {
  const returnTo = authReturnPath(await searchParams);
  const loginHref = authPathWithReturnTo("/login", returnTo);

  return (
    <AuthShell
      eyebrow="ACCOUNT / REGISTER"
      footer={
        <p>
          Already have an account?{" "}
          <Link href={loginHref} prefetch={false}>
            Sign in
          </Link>
          .
        </p>
      }
      introduction="Create the account used for licences, downloads, billing, and organisation access. We’ll verify the email address before protected actions become available."
      title="Create your IPXEase account"
    >
      <RegisterForm returnTo={returnTo} />
    </AuthShell>
  );
}
