import type { SVGProps } from "react";

import { classNames } from "./classNames";
import styles from "./brand.module.css";

type MarkPresentationProps = Omit<
  SVGProps<SVGSVGElement>,
  | "aria-describedby"
  | "aria-hidden"
  | "aria-label"
  | "aria-labelledby"
  | "children"
  | "focusable"
  | "role"
  | "tabIndex"
  | "viewBox"
>;

export interface IPXEaseMarkProps extends MarkPresentationProps {
  /** Accessible name used when the mark carries meaning without visible text. */
  label?: string;
}

function MarkGeometry() {
  return (
    <>
      <g fill="none" strokeLinecap="round" strokeWidth="7">
        <path className={styles.markRailFrost} d="M72 43 101 24" />
        <path className={styles.markRailSignal} d="M79 54h33" />
        <path className={styles.markRailPacket} d="m72 65 29 19" />
      </g>
      <g>
        <circle className={styles.markRailFrost} cx="106" cy="21" r="7" />
        <circle className={styles.markRailSignal} cx="113" cy="54" r="7" />
        <circle className={styles.markRailPacket} cx="106" cy="87" r="7" />
      </g>
      <path
        className={styles.markBody}
        fillRule="evenodd"
        d="M18 12h46c25 0 44 18 44 42S89 96 64 96H48v20H18V12Zm44 23a19 19 0 1 0 0 38 19 19 0 0 0 0-38Z"
      />
    </>
  );
}

/**
 * Meaningful IPXEase mark. Use this when no adjacent visible IPXEase wordmark exists.
 * Use DecorativeIPXEaseMark inside a lockup or when the mark is purely atmospheric.
 */
export function IPXEaseMark({ className, label = "IPXEase", ...props }: IPXEaseMarkProps = {}) {
  return (
    <svg
      {...props}
      aria-label={label}
      className={classNames(styles.mark, className)}
      // oxlint-disable-next-line jsx-a11y/prefer-tag-over-role -- The labelled inline SVG is the meaningful mark, not replaceable image content.
      role="img"
      viewBox="0 0 128 128"
    >
      <MarkGeometry />
    </svg>
  );
}

/** IPXEase mark hidden from assistive technology because nearby content supplies the meaning. */
export function DecorativeIPXEaseMark({ className, ...props }: MarkPresentationProps) {
  return (
    <svg
      {...props}
      aria-hidden="true"
      className={classNames(styles.mark, className)}
      focusable="false"
      viewBox="0 0 128 128"
    >
      <MarkGeometry />
    </svg>
  );
}
