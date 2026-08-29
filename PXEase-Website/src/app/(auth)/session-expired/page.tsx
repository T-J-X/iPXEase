import { AuthRouteState } from "@/components/auth/AuthRouteState";
import { AuthShell } from "@/components/auth/AuthShell";
import {
  authPathWithReturnTo,
  authReturnPath,
  type AuthRouteSearchParams,
} from "@/components/auth/auth-route";

export default async function SessionExpiredPage({
  searchParams,
}: {
  searchParams: AuthRouteSearchParams;
}) {
  const returnTo = authReturnPath(await searchParams);

  return (
    <AuthShell
      eyebrow="ACCOUNT / SESSION"
      introduction="Your account session ended before the protected action completed. No pending secret or credential is carried in this URL."
      title="Your session ended"
    >
      <AuthRouteState
        actionHref={authPathWithReturnTo("/login", returnTo)}
        actionLabel="Sign in again"
        detail="Sign in again, then IPXEase will return only to an approved same-origin account route."
        title="A fresh sign-in is required"
      />
    </AuthShell>
  );
}
