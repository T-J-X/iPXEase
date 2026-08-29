import Link from "next/link";

import styles from "./account.module.css";
import {
  AccountDefinitionList,
  AccountNotice,
  AccountPageHeader,
  AccountSection,
  AccountStatus,
  EntitlementStatus,
  SafeProblemNotice,
} from "./account-frame";
import {
  formatAccountDateTime,
  getEntitlementPresentation,
  getSafeMaskedSecret,
} from "./presentation";
import type {
  AccountOverviewViewModel,
  CompactLicenceViewModel,
  CompactReleaseViewModel,
} from "./types";

export function AccountOverview({
  overview,
}: {
  readonly overview: AccountOverviewViewModel;
}) {
  return (
    <>
      <AccountPageHeader
        eyebrow="Account overview"
        title={`Welcome, ${overview.displayName}`}
        description="See the entitlement, licence, activation and release facts currently projected for this account."
      />

      {overview.problem ? (
        <SafeProblemNotice problem={overview.problem} />
      ) : null}

      {overview.availability === "offline" ? (
        <AccountNotice
          title="Live account data is temporarily unavailable"
          role="alert"
        >
          <p>
            No entitlement or licence decision will be guessed while the account
            service is offline. Retry when the connection is restored.
          </p>
        </AccountNotice>
      ) : null}

      <AccountSection
        title="Current access"
        description="Paddle, Keygen and the local projection remain separate authorities."
      >
        {overview.entitlement ? (
          <div className={styles.surface}>
            <EntitlementStatus
              presentation={getEntitlementPresentation(
                overview.entitlement.state,
              )}
            />
            <AccountDefinitionList
              items={[
                { label: "Plan", value: overview.entitlement.planName },
                {
                  label: "Use rights",
                  value: overview.entitlement.commercialUseLabel,
                },
                {
                  label: "Access starts",
                  value:
                    overview.entitlement.state === "trial" &&
                    overview.entitlement.accessStartsAt === null
                      ? "First successful activation"
                      : formatAccountDateTime(
                          overview.entitlement.accessStartsAt,
                        ),
                },
                {
                  label: "Access ends",
                  value: formatAccountDateTime(
                    overview.entitlement.accessEndsAt,
                  ),
                },
                {
                  label: "Updates through",
                  value: formatAccountDateTime(
                    overview.entitlement.updatesThrough,
                  ),
                },
                {
                  label: "Active devices",
                  value:
                    overview.entitlement.activeActivations === null ||
                    overview.entitlement.activationLimit === null
                      ? "Unavailable"
                      : `${overview.entitlement.activeActivations} of ${overview.entitlement.activationLimit}`,
                },
              ]}
            />
          </div>
        ) : overview.availability === "ready" ? (
          <AccountNotice title="No active IPXEase entitlement">
            <p>This account does not currently have product access.</p>
            <div className={styles.actionRow}>
              <Link
                className={styles.textLink}
                href="/pricing"
                prefetch={false}
              >
                Review plans
              </Link>
              <Link
                className={styles.textLink}
                href="/account/billing"
                prefetch={false}
              >
                Restore a purchase
              </Link>
              <Link
                className={styles.textLink}
                href="/support"
                prefetch={false}
              >
                Contact support
              </Link>
            </div>
          </AccountNotice>
        ) : (
          <AccountNotice title="Current access is unavailable" role="alert">
            <p>
              Live entitlement state could not be checked, so this page will not
              infer whether product access is available.
            </p>
          </AccountNotice>
        )}
      </AccountSection>

      <div className={styles.overviewGrid}>
        <AccountSection title="Licence">
          <div className={styles.surface}>
            <CompactLicence licence={overview.licence} />
            <p>
              <Link
                className={styles.textLink}
                href="/account/licence"
                prefetch={false}
              >
                Manage licence
              </Link>
            </p>
          </div>
        </AccountSection>

        <AccountSection title="Current release">
          <div className={styles.surface}>
            <CompactRelease release={overview.release} />
            <p>
              <Link
                className={styles.textLink}
                href="/account/downloads"
                prefetch={false}
              >
                View eligible downloads
              </Link>
            </p>
          </div>
        </AccountSection>
      </div>

      <AccountSection title="Account identity">
        <div className={styles.surface}>
          <AccountDefinitionList
            items={[
              { label: "Name", value: overview.displayName },
              { label: "Email", value: overview.maskedEmail },
            ]}
          />
          <p>
            <Link
              className={styles.textLink}
              href="/account/profile"
              prefetch={false}
            >
              Manage profile
            </Link>
          </p>
        </div>
      </AccountSection>
    </>
  );
}

function CompactLicence({
  licence,
}: {
  readonly licence: CompactLicenceViewModel | null;
}) {
  if (licence === null || licence.state === "unavailable") {
    return (
      <AccountStatus label="Unavailable" tone="neutral">
        <p>No licence is attached to this entitlement.</p>
      </AccountStatus>
    );
  }

  const presentation = {
    active: ["Active", "positive"],
    provisioning: ["Provisioning", "warning"],
    expired: ["Expired", "neutral"],
    past_due_grace: ["Payment needs attention", "warning"],
    cancel_scheduled: ["Cancellation scheduled", "warning"],
    refunded: ["Refunded", "neutral"],
    chargeback_hold: ["Payment under review", "warning"],
    revoked: ["Revoked", "danger"],
    manual_review: ["Manual review", "warning"],
  } as const;
  const [label, tone] = presentation[licence.state];

  return (
    <div className={styles.section}>
      <AccountStatus label={label} tone={tone}>
        <p>{licence.policyLabel ?? "Licence policy unavailable"}</p>
      </AccountStatus>
      <code className={styles.secretValue} translate="no">
        {getSafeMaskedSecret(licence.maskedKey)}
      </code>
    </div>
  );
}

function CompactRelease({
  release,
}: {
  readonly release: CompactReleaseViewModel | null;
}) {
  if (release === null) {
    return (
      <AccountStatus label="Unavailable" tone="neutral">
        <p>No release projection is available.</p>
      </AccountStatus>
    );
  }

  const presentation = {
    available: ["Available", "positive", "A verified release is available."],
    paused: ["Paused", "warning", "This release is temporarily unavailable."],
    recalled: ["Recalled", "danger", "This release is no longer offered."],
    no_compatible_release: [
      "No compatible release",
      "neutral",
      "No approved release matches this account context.",
    ],
    ineligible: [
      "Not eligible",
      "neutral",
      "The current entitlement does not grant this download.",
    ],
    degraded: [
      "Temporarily unavailable",
      "warning",
      "Live release eligibility could not be checked.",
    ],
  } as const;
  const [label, tone, summary] = presentation[release.availability];

  return (
    <div className={styles.section}>
      <AccountStatus label={label} tone={tone}>
        <p>{summary}</p>
      </AccountStatus>
      <AccountDefinitionList
        items={[
          { label: "Version", value: release.version ?? "Not available" },
          {
            label: "Published",
            value: formatAccountDateTime(release.publishedAt),
          },
        ]}
      />
    </div>
  );
}
