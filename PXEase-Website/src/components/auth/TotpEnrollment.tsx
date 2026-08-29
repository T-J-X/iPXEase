"use client";

// cspell:words Enrollment otpauth

import { useActionState, useEffect } from "react";
import { QRCodeSVG } from "qrcode.react";

import { CodeField } from "@/components/ui/CodeField";
import { CopyButton } from "@/components/ui/CopyButton";
import { PasswordField } from "@/components/ui/PasswordField";
import {
  beginTotpEnrollment,
  confirmTotpEnrollment,
} from "@/features/auth/public/two-factor";

import { AuthActionFeedback } from "./AuthActionFeedback";
import { AuthPendingButton } from "./AuthPendingButton";
import {
  readTotpRecoveryHandoff,
  RecoveryCodeRevealHandoff,
} from "./RecoveryCodeReveal";
import {
  normaliseAuthActionResult,
  type AuthActionView,
} from "./auth-action-view";
import {
  readTotpSetupMaterial,
  type TotpSetupMaterial,
} from "./auth-enrolment-material";
import styles from "./auth-forms.module.css";
import { useOfflineAwareAuthView } from "./useOfflineAwareAuthView";

type TotpEnrollmentProps = {
  requiresPassword: boolean;
};

const malformedMaterialView: AuthActionView = {
  status: "error",
  problem: "unknown",
  fieldErrors: {},
};

export function TotpEnrollment({ requiresPassword }: TotpEnrollmentProps) {
  const [result, action, isPending] = useActionState(
    beginTotpEnrollment,
    undefined,
  );
  const material = readTotpSetupMaterial(result);
  const resultView = normaliseAuthActionResult(result);
  const { onSubmit, view: offlineAwareView } = useOfflineAwareAuthView(result);
  const view =
    resultView.status === "success" && !material
      ? malformedMaterialView
      : offlineAwareView;

  useEffect(() => {
    function refreshRestoredPage(event: PageTransitionEvent) {
      if (event.persisted) {
        window.location.reload();
      }
    }

    window.addEventListener("pageshow", refreshRestoredPage);
    return () => {
      window.removeEventListener("pageshow", refreshRestoredPage);
    };
  }, []);

  if (material) {
    return <TotpVerification material={material} />;
  }

  return (
    <form
      action={action}
      aria-busy={isPending}
      className={styles.form}
      onSubmit={onSubmit}
    >
      <AuthActionFeedback
        pending={isPending}
        successMessage="Authenticator setup started."
        view={view}
      />
      {requiresPassword ? (
        <PasswordField
          error={view.fieldErrors.password}
          hint="Confirm your current password before changing sign-in security."
          id="password"
          label="Current password"
          maxLength={256}
          name="password"
          purpose="current"
          required
        />
      ) : (
        <div className={styles.notice}>
          <p>Your recent passkey verification will confirm this change.</p>
        </div>
      )}
      <AuthPendingButton pendingLabel="Preparing authenticator setup…">
        Set up authenticator
      </AuthPendingButton>
    </form>
  );
}

function TotpVerification({ material }: { material: TotpSetupMaterial }) {
  const [result, action, isPending] = useActionState(
    confirmTotpEnrollment,
    undefined,
  );
  const recoveryHandoff = readTotpRecoveryHandoff(result);
  const resultView = normaliseAuthActionResult(result);
  const { onSubmit, view: offlineAwareView } = useOfflineAwareAuthView(result);
  const view =
    resultView.status === "success" && !recoveryHandoff
      ? malformedMaterialView
      : offlineAwareView;

  if (recoveryHandoff) {
    return <RecoveryCodeRevealHandoff handoff={recoveryHandoff} />;
  }

  return (
    <div className={styles.formStack}>
      <div className={styles.notice}>
        <p>
          Scan the code with an authenticator app, or enter the text key
          manually. Then enter the current six-digit code to finish setup.
        </p>
      </div>
      <figure className={styles.qrFigure}>
        <div className={styles.qrFrame}>
          <QRCodeSVG
            bgColor="#ffffff"
            fgColor="#000000"
            level="M"
            marginSize={2}
            size={224}
            title="IPXEase authenticator setup code"
            value={material.provisioningUri}
          />
        </div>
        <figcaption>
          This QR code contains the same one-time setup secret shown below.
        </figcaption>
      </figure>
      <section aria-labelledby="manual-key-title" className={styles.formStack}>
        <div>
          <h2 className={styles.sectionTitle} id="manual-key-title">
            Manual setup key
          </h2>
          <p className={styles.helper}>
            Keep this private. Anyone with it can generate your authentication
            codes.
          </p>
        </div>
        <code className={styles.manualKey}>{material.manualKey}</code>
        <CopyButton label="Copy setup key" value={material.manualKey} />
      </section>
      <form
        action={action}
        aria-busy={isPending}
        className={styles.form}
        onSubmit={onSubmit}
      >
        <AuthActionFeedback
          pending={isPending}
          successMessage="Authenticator verified."
          view={view}
        />
        <CodeField
          error={view.fieldErrors.code}
          hint="Codes change regularly. You can paste the current code."
          id="code"
          label="Authentication code"
          maxLength={8}
          minLength={6}
          name="code"
          pattern="[0-9 ]{6,8}"
          purpose="one-time-code"
          required
        />
        <AuthPendingButton pendingLabel="Verifying authenticator…">
          Verify and continue
        </AuthPendingButton>
      </form>
    </div>
  );
}
