import {
  createRouteMetadata,
  EvidenceLedger,
  SectionIndex,
  SupportRouteList,
  TrustPageShell,
} from "@/components/marketing/trust-support-legal";
import { WarningNotice } from "@/components/ui/Notice";
import { Stack } from "@/components/ui/Stack";
import { selectClaimDisclosuresForRoute } from "@/content/claims";
import { currentApprovedRelease } from "@/content/releases";
import { getRoute } from "@/content/routes";
import { licensingSupportContent } from "@/content/support";

import styles from "@/components/marketing/trust-support-legal/trust-support-legal.module.css";

// cspell:ignore lede

export const metadata = createRouteMetadata("support-licensing");

const CONTENTS = [
  { id: "start", label: "Where to start" },
  { id: "current-rights", label: "Current recommendation" },
  { id: "key-safety", label: "Key safety" },
  { id: "activation-device", label: "Activation and devices" },
  { id: "release-access", label: "Release access" },
  { id: "planned", label: "Planned boundaries" },
] as const;

export default function LicensingSupportPage() {
  const limitations = selectClaimDisclosuresForRoute("support-licensing", new Date());

  return (
    <TrustPageShell
      eyebrow={licensingSupportContent.eyebrow}
      intro={licensingSupportContent.intro}
      statusDetail="Authority remains in authenticated account routes"
      statusLabel="Keep keys private"
      statusState="signal"
      title={licensingSupportContent.headline}
    >
      <Stack gap="section">
        <SectionIndex items={CONTENTS} />

        <section className={styles.section} id="start">
          <Stack gap="content">
            <p className={styles.kicker}>First checks</p>
            <h2 className={styles.sectionHeading}>Start with account state</h2>
            <SupportRouteList
              destinations={[
                { route: getRoute(licensingSupportContent.accountRouteId) },
                { route: getRoute("account-devices") },
                { route: getRoute("account-downloads") },
                { route: getRoute("account-billing") },
                { route: getRoute(licensingSupportContent.contactRouteId) },
              ]}
            />
          </Stack>
        </section>

        <section className={styles.section} id="current-rights">
          <Stack gap="content">
            <p className={styles.kicker}>Owner-reviewed recommendation</p>
            <h2 className={styles.sectionHeading}>These boundaries are not a live entitlement</h2>
            <ul className={styles.plainList}>
              {licensingSupportContent.facts.map((fact) => (
                <li key={fact.claimIds.join(":")}>{fact.text}</li>
              ))}
            </ul>
            <WarningNotice title="Implementation and legal gates remain open">
              <span>{licensingSupportContent.intro}</span>
            </WarningNotice>
          </Stack>
        </section>

        <section className={styles.section} id="key-safety">
          <Stack gap="content">
            <p className={styles.kicker}>Secret handling</p>
            <h2 className={styles.sectionHeading}>Do not paste a full key</h2>
            <div className={styles.boundary}>
              <p>
                Public and support pages should use masked projections and opaque references. Full
                licence material belongs only in the authorised reveal or activation control that
                requests it.
              </p>
              <p>
                IPXEase support does not need a password, recovery code, access token, or full
                licence key to identify the category of an issue. The contact validator rejects
                likely secrets.
              </p>
            </div>
          </Stack>
        </section>

        <section className={styles.section} id="activation-device">
          <Stack gap="content">
            <p className={styles.kicker}>Recovery path</p>
            <h2 className={styles.sectionHeading}>Activation and device issues</h2>
            <ol className={styles.plainList}>
              <li>Sign in through the dedicated authentication route.</li>
              <li>Review the masked licence projection before taking action.</li>
              <li>
                Check the authorised device label; do not send machine fingerprints or licence
                material through the contact form.
              </li>
              <li>
                Use the account&apos;s fresh-auth flow for reveal, rotation, or deactivation when
                that control is available.
              </li>
            </ol>
          </Stack>
        </section>

        <section className={styles.section} id="release-access">
          <Stack gap="content">
            <p className={styles.kicker}>Entitlement is not release evidence</p>
            <h2 className={styles.sectionHeading}>Downloads need both gates</h2>
            <p className={styles.lede}>
              A future entitlement may authorise a download, but it cannot create a release. The
              public artifact must also have an approved immutable manifest with signing and
              notarisation evidence.
            </p>
            {currentApprovedRelease === null ? (
              <WarningNotice title="No public artifact is approved">
                <span>
                  Download troubleshooting cannot turn the current local development checkpoint into
                  a public release.
                </span>
              </WarningNotice>
            ) : null}
          </Stack>
        </section>

        <section className={styles.section} id="planned">
          <Stack gap="content">
            <p className={styles.kicker}>Not yet available</p>
            <h2 className={styles.sectionHeading}>Planned licensing boundaries</h2>
            <EvidenceLedger availability="unavailable" claims={limitations} />
          </Stack>
        </section>
      </Stack>
    </TrustPageShell>
  );
}
