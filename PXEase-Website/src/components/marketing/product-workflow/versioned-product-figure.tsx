import Image from "next/image";

import type { ProductMedia } from "./content-seams";
import { EvidenceReferences } from "./evidence-references";
import styles from "./product-workflow.module.css";

type VersionedProductFigureProps = Readonly<{
  media: ProductMedia;
}>;

function publicMediaPath(sourcePath: string): string {
  if (sourcePath.startsWith("public/")) {
    return `/${sourcePath.slice("public/".length)}`;
  }
  return sourcePath.startsWith("/") ? sourcePath : `/${sourcePath}`;
}

function ProductPreview({ media }: VersionedProductFigureProps) {
  return (
    <div className={styles.previewWindow}>
      <span className={styles.visuallyHidden}>{media.alt}</span>
      <div className={styles.previewTitlebar} aria-hidden="true">
        <span className={styles.previewTrafficLights} />
        <span>{media.title}</span>
        <span className={styles.previewState}>{media.approval}</span>
      </div>
      <div className={styles.previewWorkspace} aria-hidden="true">
        <div className={styles.previewPanel}>
          <p>{media.caption}</p>
          <h3>{media.title}</h3>
        </div>
        <div className={styles.previewPanel}>
          <p>{media.alt}</p>
        </div>
      </div>
    </div>
  );
}

function MediaUnavailable({ media }: VersionedProductFigureProps) {
  return (
    <div className={styles.previewWindow}>
      <div className={styles.previewPanel}>
        <h3>{media.title}</h3>
        <p>{media.caption}</p>
      </div>
    </div>
  );
}

function VerifiedScreenshot({ media }: VersionedProductFigureProps) {
  if (!media.sourcePath) {
    return <MediaUnavailable media={media} />;
  }

  return (
    <div className={styles.screenshotViewport}>
      <Image
        src={publicMediaPath(media.sourcePath)}
        alt={media.alt}
        fill
        sizes="(max-width: 48rem) 100vw, 58vw"
      />
    </div>
  );
}

export function VersionedProductFigure({ media }: VersionedProductFigureProps) {
  return (
    <figure
      className={styles.productFigure}
      data-media-id={media.id}
      data-media-kind={media.kind}
      data-media-approval={media.approval}
      data-ui-generation={media.uiGeneration ?? undefined}
    >
      <div className={styles.figureLabelRow}>
        <span className={styles.figureKind}>{media.title}</span>
        {media.uiGeneration ? <code translate="no">UI {media.uiGeneration}</code> : null}
      </div>

      {media.kind === "verified-screenshot" ? (
        <VerifiedScreenshot media={media} />
      ) : media.kind === "product-preview" ? (
        <ProductPreview media={media} />
      ) : (
        <MediaUnavailable media={media} />
      )}

      <figcaption className={styles.figureCaption}>
        <p>{media.caption}</p>
        {media.nativeVersion || media.reviewedAt || media.expiresAt ? (
          <p className={styles.captureMetadata}>
            {media.nativeVersion ? <span translate="no">{media.nativeVersion}</span> : null}
            {media.reviewedAt ? <time dateTime={media.reviewedAt}>{media.reviewedAt}</time> : null}
            {media.expiresAt ? <time dateTime={media.expiresAt}>{media.expiresAt}</time> : null}
          </p>
        ) : null}
        <details className={styles.mediaDescription}>
          <summary>{media.title}</summary>
          <p>{media.alt}</p>
        </details>
        <EvidenceReferences references={media.evidence} density="compact" />
      </figcaption>
    </figure>
  );
}
