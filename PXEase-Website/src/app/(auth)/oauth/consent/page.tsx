import { AuthRouteState } from "@/components/auth/AuthRouteState";
import { AuthShell } from "@/components/auth/AuthShell";
import { OAuthConsentForm } from "@/components/auth/OAuthConsentForm";
import { authPathWithReturnTo } from "@/components/auth/auth-route";
import { readOAuthConsentView } from "@/components/auth/oauth-view";
import { readOAuthConsentRequest } from "@/features/auth/public/oauth";

export default async function OAuthConsentPage() {
  const request = readOAuthConsentView(await readOAuthConsentRequest());

  return (
    <AuthShell
      eyebrow="ACCOUNT / APP ACCESS"
      introduction="Review the exact access requested by the native app. You can cancel or revoke an approved connection later."
      title="Allow app access?"
    >
      {request.state === "ready" ? (
        <OAuthConsentForm request={request} />
      ) : request.state === "authentication-required" ? (
        <AuthRouteState
          actionHref={authPathWithReturnTo("/login", "/oauth/consent")}
          actionLabel="Sign in to review"
          detail="Sign in in this browser before deciding whether to grant app access."
          title="Sign in required"
        />
      ) : (
        <AuthRouteState
          actionHref="/account/security"
          actionLabel="Open account security"
          detail="IPXEase app sign-in is disabled or this signed request is no longer valid. No access was granted."
          title="App request unavailable"
        />
      )}
    </AuthShell>
  );
}
