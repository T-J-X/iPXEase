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
  eyebrow = "IPXEase / Boot Signal",
  footer = "Discover → Prepare → Publish → Observe",
  summary = "Native macOS network-boot control room.",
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
      <div className={styles.socialRoute} aria-hidden="true">
        <span />
        <span />
        <span />
        <span />
      </div>
      <p className={styles.socialFooter}>{footer}</p>
    </div>
  );
}
