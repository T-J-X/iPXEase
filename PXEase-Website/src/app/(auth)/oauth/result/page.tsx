import { AuthShell } from "@/components/auth/AuthShell";
import { OAuthResult } from "@/components/auth/OAuthResult";
import { readOAuthResultView } from "@/components/auth/oauth-view";
import { readOAuthResult } from "@/features/auth/public/oauth";

export default async function OAuthResultPage() {
  const result = readOAuthResultView(await readOAuthResult());

  return (
    <AuthShell
      eyebrow="ACCOUNT / APP ACCESS RESULT"
      introduction="This page reports only the safe result of the app-access ceremony. It never displays an authorization code or token."
      title="App access result"
    >
      <OAuthResult result={result} />
    </AuthShell>
  );
}
