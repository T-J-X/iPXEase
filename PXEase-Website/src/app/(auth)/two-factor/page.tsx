import { AuthRouteState } from "@/components/auth/AuthRouteState";
import { AuthShell } from "@/components/auth/AuthShell";
import { TotpChallengeForm } from "@/components/auth/TwoFactorForms";
import {
  authPathWithReturnTo,
  authReturnPath,
  type AuthRouteSearchParams,
} from "@/components/auth/auth-route";
import { readSecondFactorChallengeView } from "@/components/auth/auth-route-view";
import { readSecondFactorChallenge } from "@/features/auth/public/two-factor";

export default async function TwoFactorPage({
  searchParams,
}: {
  searchParams: AuthRouteSearchParams;
}) {
  const returnTo = authReturnPath(await searchParams);
  const challenge = readSecondFactorChallengeView(
    await readSecondFactorChallenge(),
  );
  const recoveryHref = authPathWithReturnTo("/recovery-code", returnTo);
  const supportsTotp =
    challenge.state === "required" && challenge.methods.includes("totp");
  const supportsRecovery =
    challenge.state === "required" &&
    challenge.methods.includes("recovery_code");

  return (
    <AuthShell
      eyebrow="ACCOUNT / SECOND FACTOR"
      introduction="Enter one current code from your authenticator. IPXEase won’t ask you to approve repeated push prompts."
      title="Complete sign-in"
    >
      {supportsTotp ? (
        <TotpChallengeForm alternateHref={recoveryHref} returnTo={returnTo} />
      ) : challenge.state === "not-required" ? (
        <AuthRouteState
          actionHref={returnTo}
          actionLabel="Continue"
          detail="This account no longer needs an additional code for the current sign-in. Continue to the approved account route."
          title="Security check already complete"
        />
      ) : supportsRecovery ? (
        <AuthRouteState
          actionHref={recoveryHref}
          actionLabel="Use a recovery code"
          detail="This sign-in can be completed with one of the recovery codes saved during authenticator setup."
          title="Use an available recovery method"
        />
      ) : (
        <AuthRouteState
          actionHref={authPathWithReturnTo("/login", returnTo)}
          actionLabel="Sign in again"
          detail="This security check is no longer active. Start sign-in again to receive a new challenge."
          title="Security check expired"
        />
      )}
    </AuthShell>
  );
}
