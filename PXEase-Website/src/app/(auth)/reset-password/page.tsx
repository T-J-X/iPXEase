import { AuthRouteState } from "@/components/auth/AuthRouteState";
import { AuthShell } from "@/components/auth/AuthShell";
import { ResetPasswordForm } from "@/components/auth/EmailPasswordForms";
import {
  authPathWithReturnTo,
  authReturnPath,
  type AuthRouteSearchParams,
} from "@/components/auth/auth-route";
import { readPasswordResetView } from "@/components/auth/auth-route-view";
import { readPasswordResetState } from "@/features/auth/public/email-password";

export default async function ResetPasswordPage({
  searchParams,
}: {
  searchParams: AuthRouteSearchParams;
}) {
  const returnTo = authReturnPath(await searchParams);
  const resetState = readPasswordResetView(await readPasswordResetState());

  return (
    <AuthShell
      eyebrow="ACCOUNT / PASSWORD RESET"
      introduction="Choose a new password for this one-time recovery ceremony. Other account sessions end after a successful change."
      title="Set a new password"
    >
      {resetState === "ready" ? (
        <ResetPasswordForm returnTo={returnTo} />
      ) : (
        <AuthRouteState
          actionHref={authPathWithReturnTo("/forgot-password", returnTo)}
          actionLabel="Start password recovery again"
          detail="This one-time password recovery step is invalid, expired, or has already been used."
          title="Recovery step unavailable"
        />
      )}
    </AuthShell>
  );
}
