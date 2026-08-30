import type { ComponentPropsWithRef, ReactNode } from "react";

import { clsx } from "clsx";

import styles from "./feedback.module.css";

export type StatusState =
  | "action-required"
  | "authority"
  | "current"
  | "danger"
  | "failure"
  | "info"
  | "neutral"
  | "observed"
  | "qualified"
  | "signal"
  | "success"
  | "warning";

export type StatusLabelProps = Omit<ComponentPropsWithRef<"span">, "children"> & {
  detail?: ReactNode;
  label: ReactNode;
  live?: "off" | "polite";
  state?: StatusState;
};

const symbols: Record<StatusState, string> = {
  "action-required": "!",
  authority: "◆",
  current: "●",
  danger: "×",
  failure: "×",
  info: "i",
  neutral: "○",
  observed: "◆",
  qualified: "✓",
  signal: "·",
  success: "✓",
  warning: "!",
};

export function StatusLabel({
  className,
  detail,
  label,
  live = "off",
  state = "neutral",
  ...props
}: StatusLabelProps) {
  return (
    <span
      {...props}
      aria-live={live === "off" ? undefined : live}
      className={clsx(styles.status, className)}
      data-state={state}
      role={live === "polite" ? "status" : undefined}
    >
      <span aria-hidden="true" className={styles.statusSymbol}>
        {symbols[state]}
      </span>
      <span className={styles.statusLabel}>{label}</span>
      {detail ? <span className={styles.statusDetail}>{detail}</span> : null}
    </span>
  );
}
