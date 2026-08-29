import { AuthRouteState } from "@/components/auth/AuthRouteState";
import { AuthShell } from "@/components/auth/AuthShell";
import { ResendVerificationForm } from "@/components/auth/EmailPasswordForms";
import { readEmailVerificationView } from "@/components/auth/auth-route-view";
import { readEmailVerificationState } from "@/features/auth/public/email-password";

import styles from "@/components/auth/auth-forms.module.css";

export default async function VerifyEmailPage() {
  const verification = readEmailVerificationView(
    await readEmailVerificationState(),
  );

  return (
    <AuthShell
      eyebrow="ACCOUNT / EMAIL VERIFICATION"
      introduction="Verified email is required before trial activation, checkout ownership, invitations, downloads, or licence access."
      title="Verify your email address"
    >
      {verification === "verified" ? (
        <AuthRouteState
          actionHref="/passkey/setup"
          actionLabel="Set up a passkey"
          detail="Your email address is verified. A passkey is the recommended next sign-in method."
          title="Email verified"
        />
      ) : verification === "pending" ? (
        <div className={styles.formStack}>
          <div className={styles.notice} role="status">
            <h2 className={styles.sectionTitle}>Check your inbox</h2>
            <p>
              Open the latest IPXEase verification message in the same browser.
              The link is short-lived and works once.
            </p>
          </div>
          <ResendVerificationForm />
        </div>
      ) : (
        <div className={styles.formStack}>
          <AuthRouteState
            actionHref="/login"
            actionLabel="Return to sign-in"
            detail="The verification step may have expired or already been used. You can request another message below without revealing whether an account exists."
            title="Need another verification message?"
          />
          <ResendVerificationForm />
        </div>
      )}
    </AuthShell>
  );
}
