import { AuthRouteState } from "@/components/auth/AuthRouteState";
import { AuthShell } from "@/components/auth/AuthShell";

export default function AccessDeniedPage() {
  return (
    <AuthShell
      eyebrow="ACCOUNT / ACCESS"
      introduction="The account or organisation context doesn’t permit this action. This response does not confirm whether another protected object exists."
      title="Access isn’t available"
    >
      <AuthRouteState
        actionHref="/account"
        actionLabel="Return to your account"
        detail="Check the active organisation or ask an owner to review your role. If your session is old, sign in again before retrying a sensitive action."
        title="This action wasn’t completed"
      />
    </AuthShell>
  );
}
