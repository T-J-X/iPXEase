import {
  BoundaryBand,
  BoundaryBandDetail,
  BoundaryBandRow,
  BoundaryBandTerm,
} from "@/components/ui/editorial/BoundaryBand";

import type { PublicReleaseDTO } from "../public/current-release";
import type { DownloadExperienceCopy } from "./release-page-shared";
import styles from "./release-pages.module.css";

export function ClosedReleaseRecord(
  props: Readonly<{
    copy: DownloadExperienceCopy;
    release: PublicReleaseDTO;
  }>,
) {
  const recordState =
    props.release.state === "degraded"
      ? "The current public release record could not be verified."
      : "No approved public artifact record is published.";

  return (
    <section aria-labelledby="release-record-heading" className={styles.closedRecord}>
      <header className={styles.recordIntro}>
        <div>
          <p className={styles.eyebrow}>Public Release Record</p>
          <p className={styles.recordIndex}>00 / Gate Closed</p>
        </div>
        <h2 className={styles.recordTitle} id="release-record-heading">
          The Download Boundary Remains Closed
        </h2>
        <p className={styles.recordCopy}>{props.copy.requirementLabel}</p>
      </header>
      <BoundaryBand aria-label="Unavailable release decision" purpose="decision">
        <BoundaryBandRow>
          <BoundaryBandTerm>Artifact Identity</BoundaryBandTerm>
          <BoundaryBandDetail>{recordState}</BoundaryBandDetail>
        </BoundaryBandRow>
        <BoundaryBandRow>
          <BoundaryBandTerm>Download Issuance</BoundaryBandTerm>
          <BoundaryBandDetail>
            No artifact link is issued without an approved release and an independently authorised
            account request.
          </BoundaryBandDetail>
        </BoundaryBandRow>
        <BoundaryBandRow>
          <BoundaryBandTerm>{props.copy.limitationHeading}</BoundaryBandTerm>
          <BoundaryBandDetail>{props.copy.limitationBody}</BoundaryBandDetail>
        </BoundaryBandRow>
      </BoundaryBand>
    </section>
  );
}
