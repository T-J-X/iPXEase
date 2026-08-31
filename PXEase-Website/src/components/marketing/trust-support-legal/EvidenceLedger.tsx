import { EvidenceList, type EvidenceItem } from "@/components/ui/EvidenceList";
import type { PublicProductClaim } from "@/content/claims";

import styles from "./trust-support-legal.module.css";

const EVIDENCE_DATE_FORMATTER = new Intl.DateTimeFormat("en-GB", {
  dateStyle: "long",
  timeZone: "Europe/London",
});

function formatEvidenceDate(value: string): string {
  return EVIDENCE_DATE_FORMATTER.format(new Date(value));
}

function evidenceItem(
  claim: PublicProductClaim,
  availability: "available" | "unavailable",
): EvidenceItem {
  const unavailable = availability === "unavailable";

  return {
    id: claim.id,
    label: claim.short,
    status: unavailable ? "Not qualified" : "Verified",
    state: unavailable ? "warning" : "success",
    value: claim.detail,
    detail: (
      <span className={styles.claimMeta}>
        Reviewed {formatEvidenceDate(claim.reviewedAt)} · review due before{" "}
        {formatEvidenceDate(claim.expiresAt)}
        {claim.nativeVersion ? ` · ${claim.nativeVersion}` : ""}
      </span>
    ),
  };
}

export interface EvidenceLedgerProps {
  readonly availability: "available" | "unavailable";
  readonly claims: readonly PublicProductClaim[];
}

export interface EvidenceFolioProps extends EvidenceLedgerProps {
  readonly summary: string;
}

export function EvidenceLedger({ availability, claims }: EvidenceLedgerProps) {
  return (
    <EvidenceList
      className={styles.evidenceLedger}
      data-availability={availability}
      items={claims.map((claim) => evidenceItem(claim, availability))}
    />
  );
}

export function EvidenceFolio({ availability, claims, summary }: EvidenceFolioProps) {
  return (
    <details className={styles.evidenceFolio}>
      <summary>{summary}</summary>
      <EvidenceLedger availability={availability} claims={claims} />
    </details>
  );
}
