import { AuthRouteState } from "@/components/auth/AuthRouteState";
import { AuthShell } from "@/components/auth/AuthShell";
import { PasskeySetup } from "@/components/auth/PasskeySetup";
import { authPathWithReturnTo } from "@/components/auth/auth-route";
import { readPasskeySetupView } from "@/components/auth/auth-route-view";
import { readPasskeySetupState } from "@/features/auth/public/passkeys";

export default async function PasskeySetupPage() {
  const setup = readPasskeySetupView(await readPasskeySetupState());

  return (
    <AuthShell
      eyebrow="ACCOUNT / PASSKEY SETUP"
      introduction="A passkey uses your device unlock or security key and is resistant to password phishing. Password sign-in remains available as a fallback."
      title="Add a passkey"
    >
      {setup === "ready" ? (
        <>
          <PasskeySetup />
          <noscript>
            <AuthRouteState
              actionHref="/account/security"
              actionLabel="Return to account security"
              detail="Passkey setup requires browser scripting and a WebAuthn-capable secure browser context."
              title="Passkey setup needs browser support"
            />
          </noscript>
        </>
      ) : (
        <AuthRouteState
          actionHref={authPathWithReturnTo("/login", "/passkey/setup")}
          actionLabel="Confirm your identity"
          detail="A verified account and recent sign-in are required before adding a passkey."
          title="Fresh sign-in required"
        />
      )}
    </AuthShell>
  );
}
