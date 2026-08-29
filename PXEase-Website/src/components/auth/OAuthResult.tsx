import { SecondaryLinkButton } from "@/components/ui/LinkButton";

import styles from "./auth-forms.module.css";
import type { OAuthResultView } from "./oauth-view";

export function OAuthResult({ result }: { result: OAuthResultView }) {
  const copy = oauthResultCopy(result);

  return (
    <section className={styles.formStack} aria-labelledby="oauth-result-title">
      <div className={styles.notice} role="status">
        <h2 className={styles.sectionTitle} id="oauth-result-title">
          {copy.title}
        </h2>
        <p>{copy.detail}</p>
      </div>
      <SecondaryLinkButton href="/account/security">
        Open account security
      </SecondaryLinkButton>
    </section>
  );
}

function oauthResultCopy(result: OAuthResultView) {
  switch (result) {
    case "approved":
      return {
        title: "App access approved",
        detail:
          "Return to the IPXEase app to continue. You can revoke this connection from account security.",
      };
    case "cancelled":
      return {
        title: "App access cancelled",
        detail: "No new app access was granted. You can safely close this tab.",
      };
    case "expired":
      return {
        title: "This app request expired",
        detail: "Return to the app and start sign-in again.",
      };
    case "unavailable":
      return {
        title: "App sign-in is unavailable",
        detail:
          "IPXEase app sign-in isn’t enabled in this build. No access was granted.",
      };
    default:
      return {
        title: "App access wasn’t completed",
        detail:
          "Return to the app and try again. No passwords, codes, or tokens are shown on this page.",
      };
  }
}
