import { Checkbox } from "@/components/ui/Checkbox";
import { TextField } from "@/components/ui/Field";

import styles from "./account.module.css";
import { AccountActionForm } from "./account-action-form";
import {
  AccountDefinitionList,
  AccountNotice,
  AccountPageHeader,
  AccountSection,
  SafeProblemNotice,
} from "./account-frame";
import type { AccountFormAction, AccountProfileViewModel } from "./types";

export interface AccountProfileProps {
  readonly profile: AccountProfileViewModel;
  readonly updateProfileAction: AccountFormAction;
  readonly beginEmailChangeAction: AccountFormAction;
}

export function AccountProfile({
  profile,
  updateProfileAction,
  beginEmailChangeAction,
}: AccountProfileProps) {
  const mutationsAvailable = profile.availability === "ready";

  return (
    <>
      <AccountPageHeader
        eyebrow="Profile & preferences"
        title="Profile"
        description="Keep the account identity recognisable and choose optional product updates. Security notices remain enabled."
      />

      {profile.problem ? <SafeProblemNotice problem={profile.problem} /> : null}

      {!mutationsAvailable ? (
        <AccountNotice title="Profile changes are paused" role="alert">
          <p>
            Live account data is unavailable, so no profile or email change will
            be submitted. Existing details remain unchanged.
          </p>
        </AccountNotice>
      ) : null}

      <AccountSection title="Personal details">
        <div className={styles.surface}>
          <AccountActionForm
            action={updateProfileAction}
            disabled={!mutationsAvailable}
            pendingLabel="Saving…"
            returnPath="/account/profile"
            submitLabel="Save profile"
            successMessage="Profile and update preferences saved."
          >
            <TextField
              autoComplete="name"
              defaultValue={profile.displayName}
              disabled={!mutationsAvailable}
              hint="Used to identify this account in IPXEase surfaces."
              id="display-name"
              label="Display name"
              maxLength={100}
              name="displayName"
              required
            />

            <input
              name="locale"
              type="hidden"
              value={profile.locale ?? "en-GB"}
            />

            <Checkbox
              defaultChecked={profile.productUpdatesEnabled}
              disabled={!mutationsAvailable}
              id="product-updates-enabled"
              label="Receive occasional IPXEase product and release updates"
              name="productUpdatesEnabled"
              value="enabled"
            />
            <p className={styles.muted}>
              Language and region: {profile.locale ?? "Unavailable"}
            </p>
          </AccountActionForm>
        </div>
      </AccountSection>

      <AccountSection
        title="Email address"
        description="Changing the sign-in email can affect account recovery and licence ownership."
      >
        <div className={styles.surface}>
          <AccountDefinitionList
            items={[
              { label: "Current email", value: profile.maskedEmail },
              {
                label: "Verification",
                value:
                  profile.availability !== "ready"
                    ? "Unavailable"
                    : profile.emailVerified
                      ? "Verified"
                      : "Verification required",
              },
            ]}
          />

          <AccountNotice title="A protected change">
            <p>
              Email changes require a recent password or passkey confirmation.
              IPXEase confirms the change with both the old and new addresses
              and does not silently move licence ownership.
            </p>
          </AccountNotice>

          <AccountActionForm
            action={beginEmailChangeAction}
            disabled={!mutationsAvailable}
            pendingLabel="Preparing secure change…"
            returnPath="/account/profile"
            submitLabel="Send verification to new email"
            successMessage="Verification was sent to the new address. The current sign-in email remains unchanged until the protected change completes."
            variant="quiet"
          >
            <TextField
              autoComplete="email"
              disabled={!mutationsAvailable}
              hint="The server verifies fresh authentication before sending the change confirmation."
              id="new-email"
              label="New email address"
              name="email"
              required
              type="email"
            />
          </AccountActionForm>
        </div>
      </AccountSection>

      <AccountSection title="Required account messages">
        <div className={styles.surface}>
          <Checkbox
            checked
            disabled
            id="required-account-messages"
            label="Security, recovery and transaction notices"
            name="requiredAccountMessages"
            readOnly
          />
          <p className={styles.muted}>
            These messages protect the account and cannot be disabled here.
          </p>
        </div>
      </AccountSection>
    </>
  );
}
