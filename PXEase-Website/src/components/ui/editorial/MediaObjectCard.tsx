import type { ComponentPropsWithRef, ReactNode } from "react";

import { clsx } from "clsx";

import styles from "./editorial.module.css";

export type MediaObjectPurpose = "action" | "evidence" | "product" | "workflow";
export type MediaObjectScale = "feature" | "standard" | "wide";
export type MediaObjectTone = "bone" | "graphite";
export type MediaObjectCrop = "center" | "end" | "start";
export type MediaObjectMediaLayout = "crop" | "intrinsic";

export type MediaObjectLayoutProps = Omit<ComponentPropsWithRef<"section">, "children"> & {
  "aria-label": string;
  children: ReactNode;
};

export function MediaObjectLayout({ children, className, ...props }: MediaObjectLayoutProps) {
  return (
    <section {...props} className={clsx(styles.mediaObjectLayout, className)}>
      {children}
    </section>
  );
}

export type MediaObjectCardProps = Omit<ComponentPropsWithRef<"article">, "children"> & {
  "aria-labelledby": string;
  caption: ReactNode;
  children: ReactNode;
  crop?: MediaObjectCrop;
  media: ReactNode;
  mediaLayout: MediaObjectMediaLayout;
  purpose: MediaObjectPurpose;
  scale: MediaObjectScale;
  tone: MediaObjectTone;
};

export function MediaObjectCard({
  caption,
  children,
  className,
  crop = "center",
  media,
  mediaLayout,
  purpose,
  scale,
  tone,
  ...props
}: MediaObjectCardProps) {
  return (
    <article
      {...props}
      className={clsx(styles.mediaObjectCard, className)}
      data-crop={crop}
      data-media-layout={mediaLayout}
      data-purpose={purpose}
      data-scale={scale}
      data-theme={tone === "graphite" ? "dark" : "light"}
      data-tone={tone}
    >
      <figure className={styles.mediaObjectFigure}>
        <div className={styles.mediaObjectMedia}>{media}</div>
        <figcaption className={styles.mediaObjectCaption}>{caption}</figcaption>
      </figure>
      <div className={styles.mediaObjectBody}>{children}</div>
    </article>
  );
}
