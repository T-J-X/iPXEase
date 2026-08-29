import type { HomeProductMedia } from "./home-page-model";
import styles from "./home.module.css";

interface HomeProductPreviewProps {
  readonly media: HomeProductMedia;
}

interface HomeProductPreviewPanelProps {
  readonly headingLevel: "h2" | "h3";
  readonly media: HomeProductMedia;
  readonly titleId: string;
}

function safeDomId(value: string): string {
  return value.replace(/[^a-zA-Z0-9_-]/g, "-");
}

export function HomeProductPreview({ media }: HomeProductPreviewProps) {
  const mediaId = safeDomId(media.id);
  const titleId = `home-hero-${mediaId}-title`;
  const descriptionId = `home-hero-${mediaId}-description`;

  return (
    <figure
      aria-describedby={descriptionId}
      aria-labelledby={titleId}
      className={styles.productPreviewFigure}
      data-media-kind={media.kind}
    >
      <HomeProductPreviewPanel
        headingLevel="h2"
        media={media}
        titleId={titleId}
      />

      <figcaption className={styles.previewDescription} id={descriptionId}>
        {media.longDescription}
      </figcaption>
    </figure>
  );
}

export function HomeProductPreviewPanel({
  headingLevel: Heading,
  media,
  titleId,
}: HomeProductPreviewPanelProps) {
  return (
    <div className={styles.productPreview} data-media-kind={media.kind}>
      <div className={styles.previewTopline}>
        <span className={styles.previewLabel}>{media.label}</span>
      </div>

      <div className={styles.previewWorkspace}>
        <div className={styles.previewHeading}>
          <p className={styles.previewKicker}>CONTROL / EVIDENCE</p>
          <Heading className={styles.previewTitle} id={titleId}>
            {media.title}
          </Heading>
          <p>{media.summary}</p>
        </div>

        {media.facts.length > 0 ? (
          <dl className={styles.previewFacts}>
            {media.facts.map((fact) => (
              <div
                className={styles.previewFact}
                data-evidence-state={fact.state}
                key={`${fact.label}:${fact.value}`}
              >
                <dt>{fact.label}</dt>
                <dd>
                  <span className={styles.stateGlyph} aria-hidden="true" />
                  {fact.value}
                </dd>
              </div>
            ))}
          </dl>
        ) : null}
      </div>
    </div>
  );
}
