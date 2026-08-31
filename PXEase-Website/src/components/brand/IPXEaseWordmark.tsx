import type { HTMLAttributes } from "react";

import { classNames } from "./classNames";
import { DecorativeIPXEaseMark } from "./IPXEaseMark";
import styles from "./brand.module.css";

type WordmarkProps = Omit<HTMLAttributes<HTMLSpanElement>, "children">;

/** Text-first wordmark. It inherits the site typography token and remains selectable. */
export function IPXEaseWordmark({ className, ...props }: WordmarkProps) {
  return (
    <span {...props} className={classNames(styles.wordmark, className)} translate="no">
      IPXEase
    </span>
  );
}

/** Horizontal navigation and masthead lockup. */
export function IPXEaseLockup({ className, ...props }: WordmarkProps) {
  return (
    <span {...props} className={classNames(styles.lockup, className)}>
      <DecorativeIPXEaseMark className={styles.lockupMark} />
      <IPXEaseWordmark />
    </span>
  );
}

/** Stacked lockup for square media and bounded chapter openings. */
export function StackedIPXEaseLockup({ className, ...props }: WordmarkProps) {
  return (
    <span {...props} className={classNames(styles.stackedLockup, className)}>
      <DecorativeIPXEaseMark className={styles.stackedLockupMark} />
      <IPXEaseWordmark />
      <span className={styles.lockupSerial} aria-hidden="true">
        BOOT SIGNAL / 01
      </span>
    </span>
  );
}
