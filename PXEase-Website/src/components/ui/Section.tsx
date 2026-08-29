import type { ComponentPropsWithRef } from "react";

import clsx from "clsx";

import styles from "./layout.module.css";

export type SectionSurface = "plain" | "contrast" | "signal-edge" | "account";

export type SectionProps = ComponentPropsWithRef<"section"> & {
  surface?: SectionSurface;
};

export function Section({
  className,
  surface = "plain",
  ...props
}: SectionProps) {
  return (
    <section
      className={clsx(styles.section, className)}
      data-surface={surface}
      {...props}
    />
  );
}

export function EditorialSection(props: Omit<SectionProps, "surface">) {
  return <Section surface="signal-edge" {...props} />;
}

export function AccountSection(props: Omit<SectionProps, "surface">) {
  return <Section surface="account" {...props} />;
}
