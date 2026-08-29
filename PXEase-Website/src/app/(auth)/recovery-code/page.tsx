import { AuthRouteState } from "@/components/auth/AuthRouteState";
import { AuthShell } from "@/components/auth/AuthShell";
import { RecoveryCodeChallengeForm } from "@/components/auth/TwoFactorForms";
import {
  authPathWithReturnTo,
  authReturnPath,
  type AuthRouteSearchParams,
} from "@/components/auth/auth-route";
import { readSecondFactorChallengeView } from "@/components/auth/auth-route-view";
import { readSecondFactorChallenge } from "@/features/auth/public/two-factor";

export default async function RecoveryCodePage({
  searchParams,
}: {
  searchParams: AuthRouteSearchParams;
}) {
  const returnTo = authReturnPath(await searchParams);
  const challenge = readSecondFactorChallengeView(
    await readSecondFactorChallenge(),
  );
  const totpHref = authPathWithReturnTo("/two-factor", returnTo);
  const supportsRecovery =
    challenge.state === "required" &&
    challenge.methods.includes("recovery_code");
  const supportsTotp =
    challenge.state === "required" && challenge.methods.includes("totp");

  return (
    <AuthShell
      eyebrow="ACCOUNT / RECOVERY CODE"
      introduction="Use one saved recovery code when your authenticator is unavailable. A used code cannot be used again."
      title="Recover this sign-in"
    >
      {supportsRecovery ? (
        <RecoveryCodeChallengeForm
          alternateHref={totpHref}
          returnTo={returnTo}
        />
      ) : challenge.state === "not-required" ? (
        <AuthRouteState
          actionHref={returnTo}
          actionLabel="Continue"
          detail="This account no longer needs a recovery code for the current sign-in. Continue to the approved account route."
          title="Security check already complete"
        />
      ) : supportsTotp ? (
        <AuthRouteState
          actionHref={totpHref}
          actionLabel="Use an authentication code"
          detail="This sign-in can be completed with the current code from your authenticator app."
          title="Use an available security method"
        />
      ) : (
        <AuthRouteState
          actionHref={authPathWithReturnTo("/login", returnTo)}
          actionLabel="Sign in again"
          detail="This recovery check is no longer active. Start sign-in again before using a recovery code."
          title="Recovery check expired"
        />
      )}
    </AuthShell>
  );
}
