import {
  BoundaryBand,
  BoundaryBandDetail,
  BoundaryBandRow,
  BoundaryBandTerm,
} from "@/components/ui/editorial/BoundaryBand";
import { StatusLabel } from "@/components/ui/StatusLabel";

import type { PublicReleaseMetadata } from "../public/current-release";
import {
  artifactRecordLabel,
  formatReleaseBytes,
  formatReleaseDate,
  formatSupportedMacOS,
  releaseStatusState,
} from "./release-page-shared";
import styles from "./release-pages.module.css";

export function ArtifactDossier(
  props: Readonly<{
    knownLimitationLabels: readonly string[];
    release: PublicReleaseMetadata;
    state: "available" | "paused" | "recalled";
  }>,
) {
  const release = props.release;

  return (
    <div className={styles.dossier}>
      <figure aria-labelledby="release-record-heading" className={styles.artifactPlate}>
        <header className={styles.artifactHeader}>
          <div className={styles.plateHeading}>
            <p className={styles.eyebrow}>Immutable Release Manifest</p>
            <h2 className={styles.recordTitle} id="release-record-heading">
              Verified release evidence
            </h2>
          </div>
          <StatusLabel
            label={artifactRecordLabel(props.state)}
            state={releaseStatusState(props.state)}
          />
        </header>

        <div className={styles.artifactFace}>
          <div className={styles.artifactMasthead}>
            <div>
              <p className={styles.artifactKind}>Stable Channel / Immutable Artifact</p>
              <p className={styles.artifactName} translate="no">
                {release.fileName}
              </p>
            </div>
            <p className={styles.artifactVersion} translate="no">
              Version {release.version} / Build {release.buildVersion}
            </p>
          </div>
          <dl className={styles.artifactFacts}>
            <div>
              <dt>Published</dt>
              <dd>
                <time dateTime={release.publishedAt}>{formatReleaseDate(release.publishedAt)}</time>
              </dd>
            </div>
            <div>
              <dt>Package</dt>
              <dd>{formatReleaseBytes(release.sizeBytes)}</dd>
            </div>
            <div>
              <dt>Architectures</dt>
              <dd translate="no">{release.architectures.join(" / ")}</dd>
            </div>
          </dl>
          <div className={styles.digestBlock}>
            <span>Artifact SHA-256</span>
            <code className={styles.digest} translate="no">
              {release.sha256}
            </code>
          </div>
        </div>

        <figcaption className={styles.artifactCaption}>
          <p>
            This is the exact package identity approved for the release. Availability still depends
            on the current release state and an independently authorised account request.
          </p>
          <p>
            Evidence applies only to the recorded macOS range, architectures, and clean-machine
            targets below.
          </p>
        </figcaption>
      </figure>

      <div className={styles.technicalBands}>
        <section aria-labelledby="compatibility-heading" className={styles.bandSection}>
          <header className={styles.bandHeader}>
            <p className={styles.bandIndex}>01</p>
            <div>
              <p className={styles.eyebrow}>Compatibility</p>
              <h3 id="compatibility-heading">Qualified Host Range</h3>
            </div>
          </header>
          <BoundaryBand aria-label="Approved release compatibility" purpose="decision">
            <BoundaryBandRow>
              <BoundaryBandTerm>macOS</BoundaryBandTerm>
              <BoundaryBandDetail translate="no">
                {formatSupportedMacOS(release)}
              </BoundaryBandDetail>
            </BoundaryBandRow>
            <BoundaryBandRow>
              <BoundaryBandTerm>Architectures</BoundaryBandTerm>
              <BoundaryBandDetail translate="no">
                {release.architectures.join(", ")}
              </BoundaryBandDetail>
            </BoundaryBandRow>
            <BoundaryBandRow>
              <BoundaryBandTerm>Install &amp; Launch</BoundaryBandTerm>
              <BoundaryBandDetail>
                <ul className={styles.inlineList}>
                  {release.evidence.installation.testedTargets.map((target) => (
                    <li key={`${target.macOSVersion}-${target.architecture}`} translate="no">
                      macOS {target.macOSVersion} / {target.architecture}
                    </li>
                  ))}
                </ul>
              </BoundaryBandDetail>
            </BoundaryBandRow>
          </BoundaryBand>
        </section>

        <section aria-labelledby="integrity-heading" className={styles.bandSection}>
          <header className={styles.bandHeader}>
            <p className={styles.bandIndex}>02</p>
            <div>
              <p className={styles.eyebrow}>Integrity</p>
              <h3 id="integrity-heading">Artifact Verification Chain</h3>
            </div>
          </header>
          <BoundaryBand aria-label="Approved artifact integrity" purpose="authority">
            <BoundaryBandRow>
              <BoundaryBandTerm>Package</BoundaryBandTerm>
              <BoundaryBandDetail>
                <span translate="no">{release.fileName}</span> / {release.contentType} /{" "}
                {formatReleaseBytes(release.sizeBytes)}
              </BoundaryBandDetail>
            </BoundaryBandRow>
            <BoundaryBandRow>
              <BoundaryBandTerm>Apple Signing</BoundaryBandTerm>
              <BoundaryBandDetail>
                {release.evidence.signing.identity}. Team{" "}
                <span translate="no">{release.evidence.signing.teamId}</span>; hardened runtime,
                secure timestamp, and nested code verified.
              </BoundaryBandDetail>
            </BoundaryBandRow>
            <BoundaryBandRow>
              <BoundaryBandTerm>Notarisation</BoundaryBandTerm>
              <BoundaryBandDetail>
                Accepted by Apple; ticket stapled and validated. Gatekeeper assessment accepted.
              </BoundaryBandDetail>
            </BoundaryBandRow>
            <BoundaryBandRow>
              <BoundaryBandTerm>Sparkle</BoundaryBandTerm>
              <BoundaryBandDetail>
                Framework <span translate="no">{release.evidence.sparkle.frameworkVersion}</span>;
                appcast and Ed25519 enclosure signature retained with the approved record.
              </BoundaryBandDetail>
            </BoundaryBandRow>
            <BoundaryBandRow>
              <BoundaryBandTerm>Appcast SHA-256</BoundaryBandTerm>
              <BoundaryBandDetail>
                <code className={styles.digest} translate="no">
                  {release.evidence.sparkle.appcastSha256}
                </code>
              </BoundaryBandDetail>
            </BoundaryBandRow>
            <BoundaryBandRow>
              <BoundaryBandTerm>Ed25519 Signature</BoundaryBandTerm>
              <BoundaryBandDetail>
                <code className={styles.digest} translate="no">
                  {release.evidence.sparkle.edSignature}
                </code>
              </BoundaryBandDetail>
            </BoundaryBandRow>
            <BoundaryBandRow>
              <BoundaryBandTerm>Malware Scan</BoundaryBandTerm>
              <BoundaryBandDetail>
                {release.evidence.malwareScan.verdict === "clean" ? "Clean" : "Unverified"} /{" "}
                {release.evidence.malwareScan.engine} / definitions{" "}
                <time dateTime={release.evidence.malwareScan.definitionsAt}>
                  {formatReleaseDate(release.evidence.malwareScan.definitionsAt)}
                </time>
              </BoundaryBandDetail>
            </BoundaryBandRow>
          </BoundaryBand>
        </section>

        <section aria-labelledby="known-limitations-heading" className={styles.bandSection}>
          <header className={styles.bandHeader}>
            <p className={styles.bandIndex}>03</p>
            <div>
              <p className={styles.eyebrow}>Known Limitations</p>
              <h3 id="known-limitations-heading">Reviewed Release Boundaries</h3>
            </div>
          </header>
          {props.knownLimitationLabels.length > 0 ? (
            <ul className={styles.limitationList}>
              {props.knownLimitationLabels.map((limitation) => (
                <li key={limitation}>{limitation}</li>
              ))}
            </ul>
          ) : (
            <BoundaryBand aria-label="Reviewed release limitations" purpose="decision">
              <BoundaryBandRow>
                <BoundaryBandTerm>Publication</BoundaryBandTerm>
                <BoundaryBandDetail>
                  No reviewed limitation copy is available to publish in this view.
                </BoundaryBandDetail>
              </BoundaryBandRow>
            </BoundaryBand>
          )}
        </section>
      </div>
    </div>
  );
}
