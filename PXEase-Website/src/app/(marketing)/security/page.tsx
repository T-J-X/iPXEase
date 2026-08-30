import Link from "next/link";

import {
  createRouteMetadata,
  EvidenceFolio,
  SectionIndex,
  SecurityBoundaryFigure,
  SupportRouteList,
  TrustPageShell,
  TrustSection,
} from "@/components/marketing/trust-support-legal";
import { WarningNotice } from "@/components/ui/Notice";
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

const CONTROL_ROUTES = [
  getRoute("account-security"),
  getRoute("account-licence"),
  getRoute("account-downloads"),
] as const;

const CONTROL_DESTINATIONS = CONTROL_ROUTES.map((route) => ({ route }));
const REPORTING_ROUTE = getRoute(securityPageContent.reportingRouteId);
const SECURITY_BOUNDARIES = securityPageContent.boundaries.map(({ text }) => text);
const SECURITY_CLAIM_IDS = new Set([
  ...securityPageContent.boundaries.flatMap(({ claimIds }) => claimIds),
  ...securityPageContent.claimIds,
]);

export default function SecurityPage() {
  const now = new Date();
  const verified = selectVerifiedClaimsForRoute("security", now).filter(({ id }) =>
    SECURITY_CLAIM_IDS.has(id),
  );
  const limitations = selectClaimDisclosuresForRoute("security", now).filter(({ id }) =>
    SECURITY_CLAIM_IDS.has(id),
  );
  const privacyApproved = getApprovedLegalDocument("privacy", now) !== null;

  return (
    <TrustPageShell
      eyebrow={securityPageContent.eyebrow}
      intro={securityPageContent.summary}
      statusDetail="No public release manifest is approved"
      statusLabel={currentReleaseState.state}
      statusRole="publication"
      statusState="warning"
      title={securityPageContent.headline}
    >
      <div className={styles.routeBody}>
        <SectionIndex items={CONTENTS} />

        <TrustSection
          id="trust-boundary"
          kicker="Authority"
          purpose="authority"
          title="The local network boundary"
          tone="near-black"
        >
          <SecurityBoundaryFigure
            boundaries={SECURITY_BOUNDARIES}
            {...(verified[0]?.reviewedAt ? { reviewedAt: verified[0].reviewedAt } : {})}
          />
          <p className={styles.lede}>
            The boot data plane serves operational files on a trusted local network. Treat that path
            as local infrastructure, not as private transport, and do not expose it to an untrusted
            network.
          </p>
        </TrustSection>

        <TrustSection
          id="current-controls"
          kicker="Account, licence, and release"
          purpose="operation"
          title="Sensitive controls live behind their own authority"
          tone="page"
        >
          <p className={styles.lede}>
            Public pages explain state; they do not grant account, entitlement, licence, device, or
            download authority. Use the authenticated route that owns each operation.
          </p>
          <SupportRouteList destinations={CONTROL_DESTINATIONS} />
          <WarningNotice title={securityPageContent.releaseHeading}>
            <span>
              {currentApprovedRelease === null
                ? securityPageContent.releaseBody
                : "Only the artifact named by the current approved immutable manifest may be offered."}
            </span>
          </WarningNotice>
        </TrustSection>

        <TrustSection
          id="evidence"
          kicker="Current record"
          purpose="evidence"
          title="Verified boundaries"
          tone="page"
        >
          <p className={styles.lede}>
            Every item below is selected through the versioned claim registry. Stale claims fail the
            publication boundary instead of remaining green.
          </p>
          <EvidenceFolio
            availability="available"
            claims={verified}
            summary={`Review ${String(verified.length)} current claim records`}
          />
        </TrustSection>

        <TrustSection
          id="limitations"
          kicker="Not evidence"
          purpose="decision"
          title="What is not qualified"
          tone="atmosphere"
        >
          <p className={styles.lede}>
            These are limitations, not soft launch promises. No badge, certification, audit,
            compatibility range, or release state is implied.
          </p>
          <EvidenceFolio
            availability="unavailable"
            claims={limitations}
            summary={`Review ${String(limitations.length)} unqualified claim records`}
          />
        </TrustSection>

        <TrustSection
          id="report"
          kicker="Responsible contact"
          purpose="operation"
          title={securityPageContent.reportingHeading}
          tone="atmosphere"
        >
          <p className={styles.lede}>{securityPageContent.reportingBody}</p>
          <p className={styles.lede}>
            Do not send active exploit material. No vulnerability reward programme or response-time
            commitment is published.
          </p>
          {privacyApproved ? (
            <Link
              className={styles.textLink}
              href={`${REPORTING_ROUTE.path}?topic=security-concern`}
            >
              Open the security contact form
            </Link>
          ) : (
            <WarningNotice title="Security contact collection is gated">
              <span>
                The contact route is visible, but it will not collect a report until the privacy
                notice has named qualified approval. No message is sent in the current state. Review
                the{" "}
                <Link
                  className={styles.textLink}
                  href={`${REPORTING_ROUTE.path}?topic=security-concern`}
                >
                  blocked contact state
                </Link>
                .
              </span>
            </WarningNotice>
          )}
        </TrustSection>
      </div>
    </TrustPageShell>
  );
}
