import type { HTMLAttributes, ReactNode } from "react";

import { classNames } from "./classNames";
import styles from "./brand.module.css";

export type PacketLabelKind = "evidence" | "gate" | "interface" | "packet";
export type PacketLabelState = "active" | "blocked" | "neutral" | "observed" | "proven";

export interface PacketLabelProps extends Omit<HTMLAttributes<HTMLSpanElement>, "children"> {
  children: ReactNode;
  kind?: PacketLabelKind;
  state?: PacketLabelState;
}

/**
 * Compact protocol/evidence label. When state matters, the caller includes it in visible text;
 * the marker and colour never carry status on their own.
 */
export function PacketLabel({
  children,
  className,
  kind = "packet",
  state = "neutral",
  ...props
}: PacketLabelProps) {
  return (
    <span
      {...props}
      className={classNames(styles.packetLabel, className)}
      data-kind={kind}
      data-state={state}
    >
      <span className={styles.packetMarker} aria-hidden="true" />
      <span className={styles.packetText}>{children}</span>
    </span>
  );
}
