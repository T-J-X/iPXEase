// cspell:words Enrollment

import { AuthRouteState } from "@/components/auth/AuthRouteState";
import { AuthShell } from "@/components/auth/AuthShell";
import { TotpEnrollment } from "@/components/auth/TotpEnrollment";
import { authPathWithReturnTo } from "@/components/auth/auth-route";
import { readTotpEnrollmentView } from "@/components/auth/auth-route-view";
import { readTotpEnrollmentState } from "@/features/auth/public/two-factor";

export default async function TwoFactorSetupPage() {
  const setup = readTotpEnrollmentView(await readTotpEnrollmentState());

  return (
    <AuthShell
      eyebrow="ACCOUNT / AUTHENTICATOR SETUP"
      introduction="Add a time-based authenticator as a second factor, then save the one-time recovery codes."
      title="Set up an authenticator"
    >
      {setup.state === "ready" ? (
        <TotpEnrollment requiresPassword={setup.requiresPassword} />
      ) : (
        <AuthRouteState
          actionHref={authPathWithReturnTo("/login", "/two-factor/setup")}
          actionLabel="Confirm your identity"
          detail="A recent sign-in is required before changing account security."
          title="Fresh sign-in required"
        />
      )}
    </AuthShell>
  );
}
