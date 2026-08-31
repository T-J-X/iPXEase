import Image from "next/image";

// cspell:ignore OVMF

import { homeBuyerJourneyContent } from "@/content/home";

import type { HomeProductMedia } from "./home-page-model";
import styles from "./home.module.css";

interface HomeProductPreviewPanelProps {
  readonly headingLevel: "h2" | "h3";
  readonly media: HomeProductMedia;
  readonly titleId: string;
}

interface LiveRouteNode {
  readonly detail: string;
  readonly id: "source" | "mac" | "router" | "target" | "evidence";
  readonly label: string;
  readonly title: string;
}

function publicMediaPath(sourcePath: string): string {
  if (sourcePath.startsWith("public/")) {
    return `/${sourcePath.slice("public/".length)}`;
  }
  return sourcePath.startsWith("/") ? sourcePath : `/${sourcePath}`;
}

function conceptualValue(media: HomeProductMedia, index: number, fallback: string): string {
  return media.conceptualPath?.at(index)?.value ?? fallback;
}

function liveRouteNodes(media: HomeProductMedia): readonly LiveRouteNode[] {
  return [
    {
      detail: "Classify before admission",
      id: "source",
      label: "Input",
      title: conceptualValue(media, 0, "Source media"),
    },
    {
      detail: "Prepare · seal · Start / Stop",
      id: "mac",
      label: "Control",
      title: conceptualValue(media, 2, "Mac · IPXEase control plane"),
    },
    {
      detail: "DHCP leases stay here",
      id: "router",
      label: "Authority",
      title: "Existing router",
    },
    {
      detail: "Firmware boot request",
      id: "target",
      label: "Client",
      title: "Separate x86 target",
    },
    {
      detail: "Discovery → outcome",
      id: "evidence",
      label: "Evidence",
      title: conceptualValue(media, 3, "Session evidence"),
    },
  ];
}

export function HomeProductPreviewPanel({
  headingLevel: Heading,
  media,
  titleId,
}: HomeProductPreviewPanelProps) {
  const rendersConceptualEvidence =
    media.kind === "product-preview" &&
    media.status === "approved" &&
    media.facts.length > 0 &&
    media.conceptualPath !== undefined &&
    media.conceptualPath.length > 0;

  return (
    <div
      className={styles.productPreview}
      data-live-route-scene={rendersConceptualEvidence ? "" : undefined}
      data-media-kind={media.kind}
      data-media-status={media.status}
    >
      <div className={styles.previewTopline}>
        <div className={styles.previewBrand} translate="no">
          <strong>IPXEase</strong>
          <span>Route Monitor</span>
        </div>
        <span className={styles.previewLabel}>{media.label}</span>
        {rendersConceptualEvidence ? (
          <span className={styles.previewCoordinates}>Conceptual · No Live Data</span>
        ) : null}
      </div>

      {rendersConceptualEvidence ? (
        <div className={styles.previewWorkspace}>
          <aside aria-label="Control-plane boundary" className={styles.previewSidebar}>
            <p className={styles.previewSidebarTitle}>Control Plane</p>
            <dl>
              <div>
                <dt>Profile Boundary</dt>
                <dd>Named Windows / Ubuntu routes</dd>
              </div>
              <div>
                <dt>Publication</dt>
                <dd>Immutable while active</dd>
              </div>
              <div>
                <dt>Outcome Rule</dt>
                <dd>Observed evidence only</dd>
              </div>
            </dl>
          </aside>

          <div className={styles.previewRoute}>
            <header className={styles.previewHeading}>
              <div>
                <p className={styles.previewKicker}>Live Route</p>
                <Heading className={styles.previewTitle} id={titleId}>
                  {homeBuyerJourneyContent.hero.previewHeading}
                </Heading>
              </div>
              <p className={styles.previewStatement}>
                {homeBuyerJourneyContent.hero.previewSummary}
              </p>
            </header>

            <ol aria-label="Live route product preview" className={styles.previewPath}>
              {liveRouteNodes(media).map((node) => (
                <li data-route-node={node.id} key={node.id}>
                  <span aria-hidden="true" className={styles.routeNodeMarker} />
                  <span className={styles.routeNodeLabel}>{node.label}</span>
                  <strong>{node.title}</strong>
                  <small>{node.detail}</small>
                </li>
              ))}
            </ol>

            <dl className={styles.previewBoundaries}>
              <div>
                <dt>Selected Scope</dt>
                <dd>Named QEMU/OVMF UEFI route</dd>
              </div>
              <div>
                <dt>DHCP Lease Authority</dt>
                <dd>Existing router</dd>
              </div>
              <div>
                <dt>Client Boundary</dt>
                <dd>One separate x86 target route</dd>
              </div>
            </dl>

            <p className={styles.previewClassification}>{media.title}</p>
          </div>
        </div>
      ) : (
        <div className={styles.previewFallback}>
          <div className={styles.previewHeading}>
            <Heading className={styles.previewTitle} id={titleId}>
              {media.title}
            </Heading>
            <p>{media.summary}</p>
          </div>

          {media.kind === "verified-screenshot" && media.sourcePath ? (
            <div className={styles.verifiedPreview}>
              <Image
                alt={media.alt}
                fill
                sizes="(max-width: 48rem) 100vw, 58vw"
                src={publicMediaPath(media.sourcePath)}
              />
            </div>
          ) : null}
        </div>
      )}
    </div>
  );
}
