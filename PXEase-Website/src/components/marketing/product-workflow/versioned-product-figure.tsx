import Image from "next/image";

import type {
  PreviewField,
  ProductMedia,
  ProductPreviewMedia,
  VerifiedScreenshotMedia,
} from "./content-seams";
import { EvidenceReferences } from "./evidence-references";
import styles from "./product-workflow.module.css";

type VersionedProductFigureProps = Readonly<{
  media: ProductMedia;
}>;

function PreviewFieldList({ fields }: { fields: readonly PreviewField[] }) {
  return (
    <dl className={styles.previewFields}>
      {fields.map((field) => (
        <div
          key={`${field.label}:${field.value}`}
          data-tone={field.tone ?? "neutral"}
        >
          <dt>{field.label}</dt>
          <dd>{field.value}</dd>
        </div>
      ))}
    </dl>
  );
}

function ProductPreview({ media }: { media: ProductPreviewMedia }) {
  return (
    <div
      className={styles.previewWindow}
      data-appearance={media.appearance}
      role="img"
      aria-label={media.alt}
    >
      <div className={styles.previewTitlebar} aria-hidden="true">
        <span className={styles.previewTrafficLights} />
        <span>{media.windowTitle}</span>
        <span className={styles.previewState}>{media.stateLabel}</span>
      </div>
      <div className={styles.previewWorkspace} aria-hidden="true">
        {media.panels.map((panel) => (
          <div key={panel.label} className={styles.previewPanel}>
            <p>{panel.label}</p>
            <h3>{panel.title}</h3>
            <PreviewFieldList fields={panel.fields} />
          </div>
        ))}
      </div>
    </div>
  );
}

function VerifiedScreenshot({ media }: { media: VerifiedScreenshotMedia }) {
  return (
    <div
      className={styles.screenshotViewport}
      data-appearance={media.appearance}
    >
      <Image
        src={media.sourcePath}
        width={media.width}
        height={media.height}
        alt={media.alt}
        sizes="(max-width: 48rem) 100vw, 58vw"
        loading={media.priority ? "eager" : "lazy"}
        fetchPriority={media.priority ? "high" : "auto"}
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
      data-ui-generation={media.uiGeneration}
    >
      <div className={styles.figureLabelRow}>
        <span className={styles.figureKind}>{media.label}</span>
        <code translate="no">UI {media.uiGeneration}</code>
      </div>

      {media.kind === "verified-screenshot" ? (
        <VerifiedScreenshot media={media} />
      ) : (
        <ProductPreview media={media} />
      )}

      <figcaption className={styles.figureCaption}>
        <p>{media.caption}</p>
        {media.kind === "verified-screenshot" ? (
          <p className={styles.captureMetadata}>
            <span translate="no">IPXEase {media.nativeVersion}</span>
            <span translate="no">{media.nativeCommit}</span>
            <time dateTime={media.capturedAt}>{media.capturedLabel}</time>
          </p>
        ) : null}
        <details className={styles.mediaDescription}>
          <summary>Read the figure description</summary>
          <p>{media.longDescription}</p>
          {media.kind === "verified-screenshot"
            ? null
            : media.panels.map((panel) => (
                <div key={panel.label}>
                  <p className={styles.mediaPanelTitle}>{panel.title}</p>
                  <PreviewFieldList fields={panel.fields} />
                </div>
              ))}
        </details>
        <EvidenceReferences references={media.evidence} density="compact" />
      </figcaption>
    </figure>
  );
}
