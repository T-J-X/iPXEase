import type { ComponentPropsWithRef } from "react";

import clsx from "clsx";

import styles from "./feedback.module.css";

type ProgressBaseProps = Omit<
  ComponentPropsWithRef<"progress">,
  "children" | "max" | "value"
> & {
  label: string;
};

export type ProgressStateProps =
  | (ProgressBaseProps & {
      kind: "determinate";
      max?: number;
      value: number;
      valueLabel?: string;
    })
  | (ProgressBaseProps & {
      kind: "indeterminate";
      max?: never;
      value?: never;
      valueLabel?: string;
    });

export function ProgressState(props: ProgressStateProps) {
  if (props.kind === "determinate") {
    const {
      className,
      kind,
      label,
      max = 100,
      value,
      valueLabel,
      ...progressProps
    } = props;
    const validMax = Number.isFinite(max) && max > 0 ? max : 100;
    const finiteValue = Number.isFinite(value) ? value : 0;
    const displayedValue = Math.min(Math.max(finiteValue, 0), validMax);
    const displayedLabel =
      valueLabel ?? `${Math.round((displayedValue / validMax) * 100)}%`;

    return (
      <div className={styles.progress} data-kind={kind}>
        <span className={styles.progressHeader}>
          <span className={styles.progressLabel}>{label}</span>
          <span className={styles.progressValue}>{displayedLabel}</span>
        </span>
        <progress
          aria-label={label}
          aria-valuetext={displayedLabel}
          className={clsx(styles.progressElement, className)}
          max={validMax}
          value={displayedValue}
          {...progressProps}
        />
      </div>
    );
  }

  const {
    className,
    kind,
    label,
    valueLabel = "In progress",
    ...progressProps
  } = props;

  return (
    <div className={styles.progress} data-kind={kind}>
      <span className={styles.progressHeader}>
        <span className={styles.progressLabel}>{label}</span>
        <span className={styles.progressValue}>{valueLabel}</span>
      </span>
      <progress
        aria-label={label}
        aria-valuetext={valueLabel}
        className={clsx(styles.progressElement, className)}
        {...progressProps}
      />
    </div>
  );
}

export type DeterminateProgressProps = Omit<
  Extract<ProgressStateProps, { kind: "determinate" }>,
  "kind"
>;

export function DeterminateProgress(props: DeterminateProgressProps) {
  return <ProgressState kind="determinate" {...props} />;
}

export type IndeterminateProgressProps = Omit<
  Extract<ProgressStateProps, { kind: "indeterminate" }>,
  "kind"
>;

export function IndeterminateProgress(props: IndeterminateProgressProps) {
  return <ProgressState kind="indeterminate" {...props} />;
}
