import { EvidenceList, type EvidenceItem } from "@/components/ui/EvidenceList";
import type { PublicProductClaim } from "@/content/claims";

import styles from "./trust-support-legal.module.css";

function formatEvidenceDate(value: string): string {
  return new Intl.DateTimeFormat("en-GB", {
    dateStyle: "long",
    timeZone: "Europe/London",
  }).format(new Date(value));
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
        {formatEvidenceDate(claim.expiresAt)} · {claim.id}
        {claim.nativeVersion ? ` · ${claim.nativeVersion}` : ""}
      </span>
    ),
  };
}

export interface EvidenceLedgerProps {
  readonly availability: "available" | "unavailable";
  readonly claims: readonly PublicProductClaim[];
}

export function EvidenceLedger({ availability, claims }: EvidenceLedgerProps) {
  return <EvidenceList items={claims.map((claim) => evidenceItem(claim, availability))} />;
}
