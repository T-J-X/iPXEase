import {
  createRouteMetadata,
  EvidenceLedger,
  SectionIndex,
  SupportRouteList,
  TrustPageShell,
} from "@/components/marketing/trust-support-legal";
import { WarningNotice } from "@/components/ui/Notice";
import { Stack } from "@/components/ui/Stack";
import { selectClaimDisclosuresForRoute, selectVerifiedClaimsForRoute } from "@/content/claims";
import { getApprovedLegalDocument } from "@/content/legal";
import { currentApprovedRelease, currentReleaseState } from "@/content/releases";
import { getRoute } from "@/content/routes";
import { securityPageContent } from "@/content/support";

import styles from "@/components/marketing/trust-support-legal/trust-support-legal.module.css";

// cspell:ignore lede

export const metadata = createRouteMetadata("security");

const CONTENTS = [
  { id: "trust-boundary", label: "Trust boundary" },
  { id: "current-controls", label: "Current controls" },
  { id: "evidence", label: "Evidence" },
  { id: "limitations", label: "Limitations" },
  { id: "report", label: "Report a concern" },
] as const;

export default function SecurityPage() {
  const now = new Date();
  const verified = selectVerifiedClaimsForRoute("security", now);
  const limitations = selectClaimDisclosuresForRoute("security", now);
  const privacyApproved = getApprovedLegalDocument("privacy", now) !== null;
  const controlRoutes = [
    getRoute("account-security"),
    getRoute("account-licence"),
    getRoute("account-downloads"),
  ];
  const reportingRoute = getRoute(securityPageContent.reportingRouteId);

  return (
    <TrustPageShell
      eyebrow={securityPageContent.eyebrow}
      intro={securityPageContent.summary}
      statusDetail="No public release manifest is approved"
      statusLabel={currentReleaseState.state}
      statusState="warning"
      title={securityPageContent.headline}
    >
      <Stack gap="section">
        <SectionIndex items={CONTENTS} />

        <section className={styles.section} id="trust-boundary">
          <Stack gap="content">
            <p className={styles.kicker}>Authority</p>
            <h2 className={styles.sectionHeading}>The local network boundary</h2>
            <div className={styles.boundary}>
              <ul className={styles.plainList}>
                {securityPageContent.boundaries.map((boundary) => (
                  <li key={boundary.claimIds.join(":")}>{boundary.text}</li>
                ))}
              </ul>
              <p>
                The boot data plane serves operational files on a trusted local network. Treat that
                path as local infrastructure, not as private transport, and do not expose it to an
                untrusted network.
              </p>
            </div>
          </Stack>
        </section>

        <section className={styles.section} id="current-controls">
          <Stack gap="content">
            <p className={styles.kicker}>Account, licence, and release</p>
            <h2 className={styles.sectionHeading}>
              Sensitive controls live behind their own authority
            </h2>
            <p className={styles.lede}>
              Public pages explain state; they do not grant account, entitlement, licence, device,
              or download authority. Use the authenticated route that owns each operation.
            </p>
            <SupportRouteList
              destinations={controlRoutes.map((controlRoute) => ({
                route: controlRoute,
              }))}
            />
            <WarningNotice title={securityPageContent.releaseHeading}>
              <span>
                {currentApprovedRelease === null
                  ? securityPageContent.releaseBody
                  : "Only the artifact named by the current approved immutable manifest may be offered."}
              </span>
            </WarningNotice>
          </Stack>
        </section>

        <section className={styles.section} id="evidence">
          <Stack gap="content">
            <p className={styles.kicker}>Current record</p>
            <h2 className={styles.sectionHeading}>Verified boundaries</h2>
            <p className={styles.lede}>
              Every item below is selected through the versioned claim registry. Stale claims fail
              the publication boundary instead of remaining green.
            </p>
            <EvidenceLedger availability="available" claims={verified} />
          </Stack>
        </section>

        <section className={styles.section} id="limitations">
          <Stack gap="content">
            <p className={styles.kicker}>Not evidence</p>
            <h2 className={styles.sectionHeading}>What is not qualified</h2>
            <p className={styles.lede}>
              These are limitations, not soft launch promises. No badge, certification, audit,
              compatibility range, or release state is implied.
            </p>
            <EvidenceLedger availability="unavailable" claims={limitations} />
          </Stack>
        </section>

        <section className={styles.section} id="report">
          <Stack gap="content">
            <p className={styles.kicker}>Responsible contact</p>
            <h2 className={styles.sectionHeading}>{securityPageContent.reportingHeading}</h2>
            <p className={styles.lede}>{securityPageContent.reportingBody}</p>
            <p className={styles.lede}>
              Do not send active exploit material. No vulnerability reward programme or
              response-time commitment is published.
            </p>
            {privacyApproved ? (
              <Link
                className={styles.cardLink}
                href={`${reportingRoute.path}?topic=security-concern`}
              >
                Open the security contact form
              </Link>
            ) : (
              <WarningNotice title="Security contact collection is gated">
                <span>
                  The contact route is visible, but it will not collect a report until the privacy
                  notice has named qualified approval. No message is sent in the current state.
                  Review the{" "}
                  <Link
                    className={styles.inlineLink}
                    href={`${reportingRoute.path}?topic=security-concern`}
                  >
                    blocked contact state
                  </Link>
                  .
                </span>
              </WarningNotice>
            )}
          </Stack>
        </section>
      </Stack>
    </TrustPageShell>
  );
}
import Link from "next/link";
