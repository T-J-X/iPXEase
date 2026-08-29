"use client";

import { useActionState } from "react";
import { useFormStatus } from "react-dom";

import { PrimaryButton, SecondaryButton } from "@/components/ui/Button";
import { Checkbox } from "@/components/ui/Checkbox";
import { submitOAuthConsent } from "@/features/auth/public/oauth";

import { AuthActionFeedback } from "./AuthActionFeedback";
import styles from "./auth-forms.module.css";
import type { OAuthConsentView } from "./oauth-view";
import { useAuthResultNavigation } from "./useAuthResultNavigation";
import { useOfflineAwareAuthView } from "./useOfflineAwareAuthView";

type ReadyConsentRequest = Extract<OAuthConsentView, { state: "ready" }>;

export function OAuthConsentForm({
  request,
}: {
  request: ReadyConsentRequest;
}) {
  const [result, action, isPending] = useActionState(
    submitOAuthConsent,
    undefined,
  );
  const { onSubmit, view } = useOfflineAwareAuthView(result);
  useAuthResultNavigation(result);
  const requiredScopes = request.scopes.filter((scope) => scope.required);
  const optionalScopes = request.scopes.filter((scope) => !scope.required);

  return (
    <form
      action={action}
      aria-busy={isPending}
      className={styles.form}
      onSubmit={onSubmit}
    >
      <AuthActionFeedback
        pending={isPending}
        successMessage="Your choice was saved. Returning to the app…"
        view={view}
      />
      <div className={styles.consentApp}>
        <p className={styles.packetLabel}>APP REQUEST</p>
        <h2>{request.applicationName}</h2>
        <p>{request.applicationDescription}</p>
      </div>
      <div className={styles.notice}>
        <p>
          You’re signed in as <strong>{request.accountLabel}</strong>. Access
          lasts {request.grantDurationLabel} unless you revoke it sooner from
          account security.
        </p>
      </div>
      <fieldset className={styles.scopeFieldset}>
        <legend>What this app is asking to do</legend>
        {requiredScopes.length > 0 ? (
          <ul className={styles.scopeList}>
            {requiredScopes.map((scope) => (
              <li className={styles.scopeItem} key={scope.id}>
                <strong>{scope.label}</strong>
                <span>{scope.description} Required for this connection.</span>
              </li>
            ))}
          </ul>
        ) : null}
        {optionalScopes.map((scope, index) => (
          <Checkbox
            defaultChecked={scope.selectedByDefault}
            hint={scope.description}
            id={`oauth-scope-${index}`}
            key={scope.id}
            label={scope.label}
            name="optionalScopes"
            value={scope.id}
          />
        ))}
      </fieldset>
      <p className={styles.helper}>
        IPXEase will share only the access listed here. Your password, passkeys,
        authentication codes, recovery codes, and licence key are never shared
        with the app.
      </p>
      <ConsentButtons />
    </form>
  );
}

function ConsentButtons() {
  const { data, pending } = useFormStatus();
  const decision = data?.get("decision");

  return (
    <div className={styles.buttonRow}>
      <PrimaryButton
        disabled={pending}
        isPending={pending && decision === "allow"}
        name="decision"
        pendingLabel="Allowing access…"
        type="submit"
        value="allow"
      >
        Allow selected access
      </PrimaryButton>
      <SecondaryButton
        disabled={pending}
        isPending={pending && decision === "deny"}
        name="decision"
        pendingLabel="Cancelling…"
        type="submit"
        value="deny"
      >
        Cancel
      </SecondaryButton>
    </div>
  );
}
