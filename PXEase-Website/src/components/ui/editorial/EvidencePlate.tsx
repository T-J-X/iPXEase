import type { ComponentPropsWithRef, ReactNode } from "react";

import { clsx } from "clsx";

import styles from "./editorial.module.css";

export type EvidencePlatePurpose = "history" | "product" | "qualification" | "topology";
export type EvidencePlateState = "concept" | "current" | "historical";

export type EvidencePlateProps = Omit<ComponentPropsWithRef<"figure">, "children"> & {
  "aria-labelledby": string;
  children: ReactNode;
  purpose: EvidencePlatePurpose;
};

export function EvidencePlate({ children, className, purpose, ...props }: EvidencePlateProps) {
  return (
    <figure
      {...props}
      className={clsx(styles.evidencePlate, className)}
      data-purpose={purpose}
      data-theme="light"
    >
      {children}
    </figure>
  );
}

export type EvidencePlateHeaderProps = ComponentPropsWithRef<"header">;

export function EvidencePlateHeader({ className, ...props }: EvidencePlateHeaderProps) {
  return <header {...props} className={clsx(styles.evidenceHeader, className)} />;
}

const stateLabels: Record<EvidencePlateState, string> = {
  concept: "Conceptual illustration",
  current: "Current product view",
  historical: "Historical evidence",
};

export type EvidencePlateLabelProps = Omit<ComponentPropsWithRef<"span">, "children"> & {
  children?: ReactNode;
  state: EvidencePlateState;
};

export function EvidencePlateLabel({
  children,
  className,
  state,
  ...props
}: EvidencePlateLabelProps) {
  return (
    <span {...props} className={clsx(styles.evidenceLabel, className)} data-state={state}>
      {children ?? stateLabels[state]}
    </span>
  );
}

export type EvidencePlateMediaProps = ComponentPropsWithRef<"div">;

export function EvidencePlateMedia({ className, ...props }: EvidencePlateMediaProps) {
  return <div {...props} className={clsx(styles.evidenceMedia, className)} />;
}

export type EvidencePlateFrameProps = ComponentPropsWithRef<"div">;

export function EvidencePlateFrame({ className, ...props }: EvidencePlateFrameProps) {
  return <div {...props} className={clsx(styles.evidenceFrame, className)} />;
}

export type EvidencePlateCaptionProps = ComponentPropsWithRef<"figcaption">;

export function EvidencePlateCaption({ className, ...props }: EvidencePlateCaptionProps) {
  return <figcaption {...props} className={clsx(styles.evidenceCaption, className)} />;
}

export type EvidencePlateExplanationProps = ComponentPropsWithRef<"div">;

export function EvidencePlateExplanation({ className, ...props }: EvidencePlateExplanationProps) {
  return <div {...props} className={clsx(styles.evidenceExplanation, className)} />;
}
