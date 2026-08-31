import type { ComponentPropsWithRef, ReactNode } from "react";

import { clsx } from "clsx";

import styles from "./editorial.module.css";

export type MediaObjectPurpose = "action" | "evidence" | "product" | "workflow";
export type MediaObjectScale = "feature" | "standard" | "wide";
export type MediaObjectPresentation = "dossier" | "media";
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

type MediaObjectBaseProps = Omit<ComponentPropsWithRef<"article">, "children" | "onClick"> & {
  "aria-labelledby": string;
  caption: ReactNode;
  children: ReactNode;
  crop?: MediaObjectCrop;
  media: ReactNode;
  mediaLayout: MediaObjectMediaLayout;
  presentation: MediaObjectPresentation;
  scale: MediaObjectScale;
};

type StaticMediaObjectProps = MediaObjectBaseProps & {
  href?: never;
  purpose: Exclude<MediaObjectPurpose, "action">;
};

type ActionMediaObjectProps = MediaObjectBaseProps & {
  href: string;
  purpose: "action";
};

export type MediaObjectCardProps = ActionMediaObjectProps | StaticMediaObjectProps;

export function MediaObjectCard(props: MediaObjectCardProps) {
  const {
    caption,
    children,
    className,
    crop = "center",
    href,
    media,
    mediaLayout,
    presentation,
    purpose,
    scale,
    ...articleProps
  } = props;
  const labelledBy = props["aria-labelledby"];

  const content = (
    <>
      <figure className={styles.mediaObjectFigure}>
        <div className={styles.mediaObjectMedia}>{media}</div>
        <figcaption className={styles.mediaObjectCaption}>{caption}</figcaption>
      </figure>
      <div className={styles.mediaObjectBody}>{children}</div>
    </>
  );

  return (
    <article
      {...articleProps}
      className={clsx(styles.mediaObjectCard, className)}
      data-crop={crop}
      data-media-layout={mediaLayout}
      data-presentation={presentation}
      data-purpose={purpose}
      data-scale={scale}
    >
      {purpose === "action" ? (
        <a
          aria-labelledby={labelledBy}
          className={clsx(styles.mediaObjectSurface, styles.mediaObjectActionSurface)}
          href={href}
        >
          {content}
        </a>
      ) : (
        <div className={styles.mediaObjectSurface}>{content}</div>
      )}
    </article>
  );
}
