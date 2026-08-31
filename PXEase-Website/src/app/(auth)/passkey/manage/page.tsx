import { AuthRouteState } from "@/components/auth/AuthRouteState";
import { AuthShell } from "@/components/auth/AuthShell";

export default function PasskeyManagementHandoffPage() {
  return (
    <AuthShell
      eyebrow="ACCOUNT / PASSKEYS"
      introduction="Passkeys are managed with the rest of your account security settings. Sensitive changes require a recent sign-in."
      title="Manage your passkeys"
    >
      <AuthRouteState
        actionHref="/account/security"
        actionLabel="Open account security"
        detail="From account security you can add, rename, or remove passkeys and review your other sign-in methods."
        title="Continue to account security"
      />
    </AuthShell>
  );
}
