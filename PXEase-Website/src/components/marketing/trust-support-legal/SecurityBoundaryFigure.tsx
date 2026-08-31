import {
  BoundaryBand,
  BoundaryBandDetail,
  BoundaryBandRow,
  BoundaryBandTerm,
} from "@/components/ui/editorial/BoundaryBand";
import {
  EvidencePlate,
  EvidencePlateCaption,
  EvidencePlateExplanation,
  EvidencePlateHeader,
  EvidencePlateLabel,
  EvidencePlateMedia,
} from "@/components/ui/editorial/EvidencePlate";

import styles from "./trust-support-legal.module.css";

const BOUNDARY_LABELS = [
  "Network authority",
  "Service authority",
  "Published generation",
  "Evidence state",
  "Unsupported paths",
] as const;

const BOUNDARY_DATE_FORMATTER = new Intl.DateTimeFormat("en-GB", {
  dateStyle: "long",
  timeZone: "Europe/London",
});

function formatEvidenceDate(value: string): string {
  return BOUNDARY_DATE_FORMATTER.format(new Date(value));
}

export interface SecurityBoundaryFigureProps {
  readonly boundaries: readonly string[];
  readonly reviewedAt?: string;
}

export function SecurityBoundaryFigure({ boundaries, reviewedAt }: SecurityBoundaryFigureProps) {
  return (
    <EvidencePlate
      aria-labelledby="security-boundary-caption"
      className={styles.boundaryFigure}
      purpose="topology"
    >
      <EvidencePlateHeader className={styles.boundaryHeader}>
        <EvidencePlateLabel state="concept">Conceptual boundary model</EvidencePlateLabel>
        {reviewedAt ? (
          <span className={styles.figureDate}>
            Claims reviewed {formatEvidenceDate(reviewedAt)}
          </span>
        ) : null}
      </EvidencePlateHeader>
      <EvidencePlateMedia>
        <BoundaryBand aria-label="Current public security boundaries" purpose="authority">
          {boundaries.map((boundary, index) => (
            <BoundaryBandRow className={styles.boundaryRow} key={boundary}>
              <BoundaryBandTerm>
                {BOUNDARY_LABELS[index] ?? `Boundary ${String(index + 1)}`}
              </BoundaryBandTerm>
              <BoundaryBandDetail>{boundary}</BoundaryBandDetail>
            </BoundaryBandRow>
          ))}
        </BoundaryBand>
      </EvidencePlateMedia>
      <EvidencePlateCaption className={styles.boundaryCaption} id="security-boundary-caption">
        Current public boundary model. This is not a certification, compatibility matrix, or
        network-isolation claim.
      </EvidencePlateCaption>
      <EvidencePlateExplanation className={styles.boundaryExplanation}>
        Router authority, operator-started services, immutable publication state, and current
        evidence remain separate decisions.
      </EvidencePlateExplanation>
    </EvidencePlate>
  );
}
