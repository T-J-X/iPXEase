import type { HTMLAttributes, ReactNode } from "react";

import { classNames } from "./classNames";
import { DecorativeIPXEaseMark } from "./IPXEaseMark";
import styles from "./brand.module.css";

export type SocialCardTone = "dark" | "light";

export interface SocialCardProps extends Omit<
  HTMLAttributes<HTMLDivElement>,
  "children" | "title"
> {
  eyebrow?: string;
  footer?: ReactNode;
  summary?: string;
  title: string;
  tone?: SocialCardTone;
}

/** Static, product-UI-free composition for Open Graph and social-image renderers. */
export function SocialCard({
  className,
  eyebrow = "IPXEase / Network boot from macOS",
  footer = "One selected Windows or Linux x86 route · not concurrent-client evidence",
  summary = "Swift-native Mac GUI and control plane. The router keeps DHCP leases.",
  title,
  tone = "dark",
  ...props
}: SocialCardProps) {
  return (
    <div {...props} className={classNames(styles.socialCard, className)} data-tone={tone}>
      <div className={styles.socialIdentity}>
        <DecorativeIPXEaseMark className={styles.socialMark} />
        <span translate="no">IPXEase</span>
      </div>
      <p className={styles.socialEyebrow}>{eyebrow}</p>
      <p className={styles.socialTitle}>{title}</p>
      <p className={styles.socialSummary}>{summary}</p>
      <svg
        aria-hidden="true"
        className={styles.socialSystem}
        focusable="false"
        viewBox="0 0 420 360"
      >
        <path className={styles.socialPlane} d="M36 68h348l20 160H16z" />
        <path
          className={styles.socialDeviceDark}
          d="M48 100h126l8 8v70H40v-70zM92 100h38v5H92M40 178h142l-18 12H58z"
        />
        <path
          className={styles.socialDeviceDark}
          d="M288 88h78v54h-78zM298 100h58M298 112h58M298 124h38"
        />
        <path
          className={styles.socialDeviceDark}
          d="M286 166h90v42h-90zM302 180h14v12h-14M324 180h14v12h-14M346 186h14"
        />
        <path
          className={styles.socialDeviceLight}
          d="M40 252h96v56H40zM82 308v12M62 320h40M148 264h20v52h-20"
        />
        <path
          className={styles.socialDeviceLight}
          d="M282 252h96v56h-96zM324 308v12M304 320h40M254 264h20v52h-20"
        />
        <path
          className={styles.socialConceptual}
          d="M288 116H220v30h-56M330 208v22H220M174 176v54h46"
        />
        <path className={styles.socialFlow} d="M220 230H100v22" />
        <path className={styles.socialAlternative} d="M220 230h110v22" />
        <path className={styles.socialReturn} d="M100 252v-34h74v-42" />
        <path className={styles.socialGate} d="M190 174v58" />
      </svg>
      <p className={styles.socialFooter}>{footer}</p>
    </div>
  );
}
