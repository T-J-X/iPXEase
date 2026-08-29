import Link from "next/link";

import styles from "./account.module.css";
import { AccountActionForm } from "./account-action-form";
import {
  AccountDefinitionList,
  AccountNotice,
  AccountPageHeader,
  AccountSection,
  AccountStatus,
  SafeProblemNotice,
} from "./account-frame";
import { LicenceSecretControls } from "./licence-secret-controls";
import { formatAccountDateTime, getSafeMaskedSecret } from "./presentation";
import type { AccountFormAction, LicenceViewModel } from "./types";

export interface AccountLicenceProps {
  readonly licence: LicenceViewModel;
  readonly rotateRequestKey: string;
  readonly rotateLicenceAction: AccountFormAction;
}

export function AccountLicence({
  licence,
  rotateRequestKey,
  rotateLicenceAction,
}: AccountLicenceProps) {
  const maskedKey = getSafeMaskedSecret(licence.maskedKey);
  const mutationAvailable = licence.availability === "ready";

  return (
    <>
      <AccountPageHeader
        eyebrow="Licence authority"
        title="Licence"
        description="Review the policy, update coverage, expiry and activation limit currently projected from the licensing authority."
      />

      {licence.problem ? <SafeProblemNotice problem={licence.problem} /> : null}

      {licence.availability !== "ready" ? (
        <AccountNotice title="Live licence actions are paused" role="alert">
          <p>
            The last safe summary can remain visible, but reveal, rotation and
            other privileged changes wait for the authoritative service to
            recover.
          </p>
        </AccountNotice>
      ) : null}

      <AccountSection title="Licence status">
        <div className={styles.surface}>
          <LicenceStatus state={licence.state} />
          <AccountDefinitionList
            items={[
              { label: "Plan", value: licence.planName ?? "Not available" },
              {
                label: "Policy",
                value: licence.policyLabel ?? "Not available",
              },
              {
                label: "Issued",
                value: formatAccountDateTime(licence.issuedAt),
              },
              {
                label: "Expires",
                value: formatAccountDateTime(licence.expiresAt),
              },
              {
                label: "Updates through",
                value: formatAccountDateTime(licence.updatesThrough),
              },
              {
                label: "Active devices",
                value:
                  licence.state === "unavailable"
                    ? "Not available"
                    : `${licence.activeActivations} of ${licence.activationLimit}`,
              },
              {
                label: "Last checked",
                value: formatAccountDateTime(licence.lastReconciledAt),
              },
            ]}
          />
        </div>
      </AccountSection>

      <AccountSection
        title="Licence key"
        description="The full key is bearer-like secret material and is masked by default."
      >
        {licence.revealAllowed &&
        mutationAvailable &&
        maskedKey !== "Key unavailable" ? (
          <LicenceSecretControls maskedKey={maskedKey} />
        ) : (
          <div className={styles.secret}>
            <p className={styles.fieldLabel}>Licence key</p>
            <code className={styles.secretValue} translate="no">
              {maskedKey}
            </code>
            <p className={styles.muted}>
              Full reveal is unavailable for the current licence or service
              state.
            </p>
          </div>
        )}
      </AccountSection>

      <AccountSection
        title="Rotate this key"
        description="Rotation invalidates the previous key and can interrupt devices that still use it."
      >
        <div className={styles.surface}>
          {licence.rotateAllowed && mutationAvailable ? (
            <details>
              <summary className={styles.summary}>Review key rotation</summary>
              <div className={styles.detailsBody}>
                <AccountNotice title="This cannot be undone">
                  <p>
                    Continue only after checking every device that depends on
                    the current key. Fresh authentication and MFA are required;
                    the server rechecks ownership immediately before rotation.
                  </p>
                </AccountNotice>
                <AccountActionForm
                  action={rotateLicenceAction}
                  pendingLabel="Rotating securely…"
                  returnPath="/account/licence"
                  submitLabel="Rotate licence key"
                  successMessage="The licence key was rotated. The previous full key no longer works."
                  variant="danger"
                >
                  <input
                    name="requestKey"
                    type="hidden"
                    value={rotateRequestKey}
                  />
                </AccountActionForm>
              </div>
            </details>
          ) : (
            <p className={styles.muted}>
              Key rotation is unavailable for the current licence or service
              state.
            </p>
          )}
        </div>
      </AccountSection>

      <AccountSection title="Activation help">
        <div className={styles.surface}>
          <p className={styles.bodyCopy}>
            Device labels are customer-defined and identifiers stay
            pseudonymous. Manage active assignments without exposing serial
            numbers, MAC addresses or hardware fingerprints.
          </p>
          <div className={styles.actionRow}>
            <Link
              className={styles.textLink}
              href="/account/devices"
              prefetch={false}
            >
              Manage devices
            </Link>
            <Link
              className={styles.textLink}
              href="/support/licensing"
              prefetch={false}
            >
              Licensing support
            </Link>
          </div>
        </div>
      </AccountSection>
    </>
  );
}

function LicenceStatus({
  state,
}: {
  readonly state: LicenceViewModel["state"];
}) {
  const presentations = {
    active: [
      "Active",
      "positive",
      "The licensing authority currently reports this licence as active.",
    ],
    provisioning: [
      "Provisioning",
      "warning",
      "Licence setup is still reconciling. No success is assumed yet.",
    ],
    expired: [
      "Expired",
      "neutral",
      "This licence is outside its active period.",
    ],
    past_due_grace: [
      "Payment needs attention",
      "warning",
      "The authoritative projection reports a bounded grace period.",
    ],
    cancel_scheduled: [
      "Cancellation scheduled",
      "warning",
      "Access remains available until the confirmed end date.",
    ],
    refunded: [
      "Refunded",
      "neutral",
      "The authoritative projection records this entitlement as refunded.",
    ],
    chargeback_hold: [
      "Payment under review",
      "warning",
      "Privileged licence changes are paused while payment is reviewed.",
    ],
    revoked: ["Revoked", "danger", "This licence cannot grant product access."],
    manual_review: [
      "Manual review",
      "warning",
      "The licence needs review before privileged actions can continue.",
    ],
    unavailable: [
      "Unavailable",
      "neutral",
      "No licence is attached to the current entitlement.",
    ],
  } as const;
  const [label, tone, summary] = presentations[state];

  return (
    <AccountStatus label={label} tone={tone}>
      <p>{summary}</p>
    </AccountStatus>
  );
}
