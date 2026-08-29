import Link from "next/link";

import { PasswordField } from "@/components/ui/PasswordField";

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
import { formatAccountDateTime } from "./presentation";
import { RecoveryCodesControl } from "./recovery-codes-control";
import type {
  AccountFormAction,
  PasskeyViewModel,
  SecurityViewModel,
  SessionViewModel,
} from "./types";

export interface AccountSecurityProps {
  readonly model: SecurityViewModel;
  readonly changePasswordAction: AccountFormAction;
  readonly deletePasskeyAction: AccountFormAction;
  readonly disableTotpAction: AccountFormAction;
  readonly revokeSessionAction: AccountFormAction;
  readonly revokeOtherSessionsAction: AccountFormAction;
}

export function AccountSecurity({
  model,
  changePasswordAction,
  deletePasskeyAction,
  disableTotpAction,
  revokeSessionAction,
  revokeOtherSessionsAction,
}: AccountSecurityProps) {
  const mutationsAvailable = model.availability === "ready";

  return (
    <>
      <AccountPageHeader
        eyebrow="Authentication & sessions"
        title="Security"
        description="Manage passkeys, password fallback, TOTP, recovery codes and active sessions through fresh server-side checks."
      />

      {model.problem ? <SafeProblemNotice problem={model.problem} /> : null}

      {!mutationsAvailable ? (
        <AccountNotice title="Security changes are paused" role="alert">
          <p>
            The account service is unavailable. Existing security factors and
            sessions are not changed, and the browser does not assume a cached
            fresh-auth or MFA state.
          </p>
        </AccountNotice>
      ) : null}

      <AccountSection
        title="Sign-in methods"
        description="Passkeys are recommended; a long password remains the interoperable fallback."
      >
        <div className={styles.surfaceGrid}>
          <div className={styles.surface}>
            <AccountStatus
              label={
                model.passwordConfigured === null
                  ? "Password state unavailable"
                  : model.passwordConfigured
                    ? "Password configured"
                    : "No password"
              }
              tone={model.passwordConfigured ? "positive" : "neutral"}
            >
              <p>
                {model.passwordConfigured === null
                  ? "The password state could not be checked."
                  : model.passwordConfigured
                    ? "A password fallback is available."
                    : "This account does not currently have a password fallback."}
              </p>
            </AccountStatus>
            {mutationsAvailable && model.passwordConfigured ? (
              <details>
                <summary className={styles.summary}>
                  Review password change
                </summary>
                <div className={styles.detailsBody}>
                  <AccountActionForm
                    action={changePasswordAction}
                    pendingLabel="Changing password…"
                    returnPath="/account/security"
                    submitLabel="Change password"
                    successMessage="The password was changed and other sessions were ended."
                  >
                    <PasswordField
                      id="current-password"
                      label="Current password"
                      name="currentPassword"
                      purpose="current"
                      required
                    />
                    <PasswordField
                      hint="Use 12 or more characters and a password you do not use elsewhere."
                      id="new-password"
                      label="New password"
                      minLength={12}
                      name="password"
                      purpose="new"
                      required
                    />
                    <PasswordField
                      id="confirm-password"
                      label="Confirm new password"
                      minLength={12}
                      name="confirmPassword"
                      purpose="new"
                      required
                    />
                  </AccountActionForm>
                </div>
              </details>
            ) : mutationsAvailable && model.passwordConfigured === false ? (
              <p>
                <Link
                  className={styles.textLink}
                  href="/forgot-password"
                  prefetch={false}
                >
                  Set a password through verified email recovery
                </Link>
              </p>
            ) : null}
          </div>

          <div className={styles.surface}>
            <AccountStatus
              label={`${model.passkeys.length} passkey${model.passkeys.length === 1 ? "" : "s"}`}
              tone={model.passkeys.length > 0 ? "positive" : "neutral"}
            >
              <p>
                Passkeys resist phishing and keep credentials off the server.
              </p>
            </AccountStatus>
            {mutationsAvailable ? (
              <p>
                <Link
                  className={styles.textLink}
                  href="/passkey/setup"
                  prefetch={false}
                >
                  Add a passkey securely
                </Link>
              </p>
            ) : null}
          </div>
        </div>

        {model.passkeys.length > 0 ? (
          <ul className={styles.recordList}>
            {model.passkeys.map((passkey) => (
              <PasskeyRecord
                deletePasskeyAction={deletePasskeyAction}
                key={passkey.id}
                mutationsAvailable={mutationsAvailable}
                passkey={passkey}
              />
            ))}
          </ul>
        ) : model.availability === "ready" ? (
          <AccountNotice title="No passkeys enrolled">
            <p>Add a passkey from a private device you control.</p>
          </AccountNotice>
        ) : null}
      </AccountSection>

      <AccountSection
        title="Multi-factor authentication"
        description="A full licence-key reveal always requires MFA. If it is not enrolled, IPXEase asks you to enrol rather than weakening the gate."
      >
        <div className={styles.surfaceGrid}>
          <div className={styles.surface}>
            <AccountStatus
              label={
                model.totpEnabled === null
                  ? "TOTP state unavailable"
                  : model.totpEnabled
                    ? "TOTP enabled"
                    : "TOTP not enabled"
              }
              tone={model.totpEnabled ? "positive" : "warning"}
            >
              <p>
                {model.totpEnabled === null
                  ? "The authenticator state could not be checked."
                  : model.totpEnabled
                    ? "An authenticator app can supply the second factor."
                    : "Set up an authenticator app before revealing full licence material."}
              </p>
            </AccountStatus>
            {mutationsAvailable ? (
              model.totpEnabled ? (
                <details>
                  <summary className={styles.summary}>
                    Review TOTP removal
                  </summary>
                  <div className={styles.detailsBody}>
                    <AccountNotice title="Removing TOTP changes account recovery">
                      <p>
                        Fresh authentication and an enrolled factor are
                        required. Existing recovery material may need rotation
                        afterwards.
                      </p>
                    </AccountNotice>
                    <AccountActionForm
                      action={disableTotpAction}
                      pendingLabel="Removing TOTP…"
                      returnPath="/account/security"
                      submitLabel="Remove TOTP"
                      successMessage="TOTP was removed. Review the remaining recovery methods now."
                      variant="danger"
                    />
                  </div>
                </details>
              ) : (
                <p>
                  <Link
                    className={styles.textLink}
                    href="/two-factor/setup"
                    prefetch={false}
                  >
                    Set up TOTP securely
                  </Link>
                </p>
              )
            ) : null}
          </div>

          <div className={styles.surface}>
            <AccountStatus label="Recovery codes" tone="neutral">
              <p>
                {model.recoveryCodesRemaining === null
                  ? "Recovery-code count is unavailable."
                  : `${model.recoveryCodesRemaining} unused recovery codes remain.`}
              </p>
            </AccountStatus>
            <p className={styles.muted}>
              New codes are shown once in the protected recovery flow.
              Generating them invalidates every previous code.
            </p>
            {mutationsAvailable && model.totpEnabled ? (
              <details>
                <summary className={styles.summary}>
                  Review recovery-code replacement
                </summary>
                <div className={styles.detailsBody}>
                  <RecoveryCodesControl />
                </div>
              </details>
            ) : null}
          </div>
        </div>
      </AccountSection>

      <AccountSection
        title="Active sessions"
        description="Locations are approximate security context, not precise tracking."
      >
        {model.sessions.length > 1 && mutationsAvailable ? (
          <div className={styles.surface}>
            <AccountActionForm
              action={revokeOtherSessionsAction}
              pendingLabel="Revoking other sessions…"
              returnPath="/account/security"
              submitLabel="Sign out all other sessions"
              successMessage="All other sessions were signed out."
              variant="danger"
            />
          </div>
        ) : null}

        {model.sessions.length > 0 ? (
          <ul className={styles.recordList}>
            {model.sessions.map((session) => (
              <SessionRecord
                key={session.id}
                mutationsAvailable={mutationsAvailable}
                revokeSessionAction={revokeSessionAction}
                session={session}
              />
            ))}
          </ul>
        ) : model.availability === "ready" ? (
          <AccountNotice title="No session records">
            <p>No active session details are available.</p>
          </AccountNotice>
        ) : null}
      </AccountSection>
    </>
  );
}

function PasskeyRecord({
  deletePasskeyAction,
  mutationsAvailable,
  passkey,
}: {
  readonly deletePasskeyAction: AccountFormAction;
  readonly mutationsAvailable: boolean;
  readonly passkey: PasskeyViewModel;
}) {
  return (
    <li className={styles.record}>
      <div className={styles.recordHeader}>
        <h3 className={styles.recordTitle}>{passkey.label}</h3>
        <span className={styles.telemetry}>Passkey</span>
      </div>
      <AccountDefinitionList
        items={[
          { label: "Added", value: formatAccountDateTime(passkey.createdAt) },
          {
            label: "Last used",
            value: formatAccountDateTime(passkey.lastUsedAt),
          },
        ]}
      />
      {mutationsAvailable ? (
        <details>
          <summary className={styles.summary}>Review passkey removal</summary>
          <div className={styles.detailsBody}>
            <AccountNotice title={`Remove ${passkey.label}?`}>
              <p>
                Make sure another sign-in and recovery method is available. The
                server checks fresh authentication before removal.
              </p>
            </AccountNotice>
            <AccountActionForm
              action={deletePasskeyAction}
              pendingLabel="Removing passkey…"
              returnPath="/account/security"
              submitLabel={`Remove ${passkey.label}`}
              successMessage={`${passkey.label} was removed.`}
              variant="danger"
            >
              {/* ASVS 8.2.2: the server authorises this opaque record again. */}
              <input name="passkeyId" type="hidden" value={passkey.id} />
            </AccountActionForm>
          </div>
        </details>
      ) : null}
    </li>
  );
}

function SessionRecord({
  mutationsAvailable,
  revokeSessionAction,
  session,
}: {
  readonly mutationsAvailable: boolean;
  readonly revokeSessionAction: AccountFormAction;
  readonly session: SessionViewModel;
}) {
  return (
    <li className={styles.record}>
      <div className={styles.recordHeader}>
        <h3 className={styles.recordTitle}>{session.label}</h3>
        <span className={styles.telemetry}>
          {session.isCurrent ? "Current session" : "Active session"}
        </span>
      </div>
      <AccountDefinitionList
        items={[
          { label: "Browser", value: session.browser },
          { label: "Platform", value: session.platform },
          {
            label: "Approximate location",
            value: session.approximateLocation ?? "Not available",
          },
          {
            label: "First seen",
            value: formatAccountDateTime(session.firstSeenAt),
          },
          {
            label: "Last seen",
            value: formatAccountDateTime(session.lastSeenAt),
          },
          {
            label: "Expires",
            value: formatAccountDateTime(session.expiresAt),
          },
        ]}
      />
      {!session.isCurrent && mutationsAvailable ? (
        <details>
          <summary className={styles.summary}>
            Review session revocation
          </summary>
          <div className={styles.detailsBody}>
            <AccountActionForm
              action={revokeSessionAction}
              pendingLabel="Revoking session…"
              returnPath="/account/security"
              submitLabel={`Sign out ${session.label}`}
              successMessage={`${session.label} was signed out.`}
              variant="danger"
            >
              {/* ASVS 8.2.2: the server scopes this opaque session to its principal. */}
              <input name="sessionId" type="hidden" value={session.id} />
            </AccountActionForm>
          </div>
        </details>
      ) : null}
    </li>
  );
}
