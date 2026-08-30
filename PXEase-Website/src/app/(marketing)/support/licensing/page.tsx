import {
  createRouteMetadata,
  EvidenceLedger,
  SectionIndex,
  SupportRouteList,
  TrustPageShell,
  TrustSection,
} from "@/components/marketing/trust-support-legal";
import { WarningNotice } from "@/components/ui/Notice";
import {
  BoundaryBand,
  BoundaryBandDetail,
  BoundaryBandRow,
  BoundaryBandTerm,
} from "@/components/ui/editorial/BoundaryBand";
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

const LICENSING_DESTINATIONS = [
  { route: getRoute(licensingSupportContent.accountRouteId) },
  { route: getRoute("account-devices") },
  { route: getRoute("account-downloads") },
  { route: getRoute("account-billing") },
  { route: getRoute(licensingSupportContent.contactRouteId) },
] as const;

export default function LicensingSupportPage() {
  const limitations = selectClaimDisclosuresForRoute("support-licensing", new Date());

  return (
    <TrustPageShell
      eyebrow={licensingSupportContent.eyebrow}
      intro={licensingSupportContent.intro}
      statusDetail="Authority remains in authenticated account routes"
      statusLabel="Keep keys private"
      statusState="warning"
      title={licensingSupportContent.headline}
    >
      <div className={styles.routeBody}>
        <SectionIndex items={CONTENTS} />

        <TrustSection
          id="start"
          kicker="Step 1 of 6 · First checks"
          purpose="operation"
          title="Start with account state"
          tone="page"
        >
          <SupportRouteList destinations={LICENSING_DESTINATIONS} />
        </TrustSection>

        <TrustSection
          id="current-rights"
          kicker="Step 2 of 6 · Owner-reviewed recommendation"
          purpose="decision"
          title="These boundaries are not a live entitlement"
          tone="page"
        >
          <ul className={styles.plainList}>
            {licensingSupportContent.facts.map((fact) => (
              <li key={fact.claimIds.join(":")}>{fact.text}</li>
            ))}
          </ul>
          <WarningNotice title="Implementation and legal gates remain open">
            <span>{licensingSupportContent.intro}</span>
          </WarningNotice>
        </TrustSection>

        <TrustSection
          id="key-safety"
          kicker="Step 3 of 6 · Secret handling"
          purpose="authority"
          title="Do not paste a full key"
          tone="page"
        >
          <BoundaryBand aria-label="Licence key handling boundary" purpose="authority">
            <BoundaryBandRow>
              <BoundaryBandTerm>Public support</BoundaryBandTerm>
              <BoundaryBandDetail>
                Public and support pages should use masked projections and opaque references. Full
                licence material belongs only in the authorised reveal or activation control that
                requests it.
              </BoundaryBandDetail>
            </BoundaryBandRow>
            <BoundaryBandRow>
              <BoundaryBandTerm>Keep private</BoundaryBandTerm>
              <BoundaryBandDetail>
                IPXEase support does not need a password, recovery code, access token, or full
                licence key to identify the category of an issue. The contact validator rejects
                likely secrets.
              </BoundaryBandDetail>
            </BoundaryBandRow>
          </BoundaryBand>
        </TrustSection>

        <TrustSection
          id="activation-device"
          kicker="Step 4 of 6 · Recovery path"
          purpose="operation"
          title="Activation and device issues"
          tone="atmosphere"
        >
          <ol className={styles.procedureList}>
            <li>Sign in through the dedicated authentication route.</li>
            <li>Review the masked licence projection before taking action.</li>
            <li>
              Check the authorised device label; do not send machine fingerprints or licence
              material through the contact form.
            </li>
            <li>
              Use the account&apos;s fresh-auth flow for reveal, rotation, or deactivation when that
              control is available.
            </li>
          </ol>
        </TrustSection>

        <TrustSection
          id="release-access"
          kicker="Step 5 of 6 · Entitlement is not release evidence"
          purpose="decision"
          title="Downloads need both gates"
          tone="atmosphere"
        >
          <p className={styles.lede}>
            A future entitlement may authorise a download, but it cannot create a release. The
            public artifact must also have an approved immutable manifest with signing and
            notarisation evidence.
          </p>
          {currentApprovedRelease === null ? (
            <div className={styles.publicationGate}>
              <p className={styles.publicationState}>No public artifact is approved</p>
              <p>
                Download troubleshooting cannot turn the current local development checkpoint into a
                public release.
              </p>
            </div>
          ) : null}
        </TrustSection>

        <TrustSection
          id="planned"
          kicker="Step 6 of 6 · Not yet available"
          purpose="evidence"
          title="Planned licensing boundaries"
          tone="atmosphere"
        >
          <EvidenceLedger availability="unavailable" claims={limitations} />
        </TrustSection>
      </div>
    </TrustPageShell>
  );
}
