import type { ComponentPropsWithRef } from "react";

import clsx from "clsx";

import styles from "./layout.module.css";

export type StackGap = "compact" | "control" | "content" | "section";

export type StackProps = ComponentPropsWithRef<"div"> & {
  gap?: StackGap;
};

export function Stack({ className, gap = "content", ...props }: StackProps) {
  return (
    <div className={clsx(styles.stack, className)} data-gap={gap} {...props} />
  );
}

export function CompactStack(props: Omit<StackProps, "gap">) {
  return <Stack gap="compact" {...props} />;
}

export function ControlStack(props: Omit<StackProps, "gap">) {
  return <Stack gap="control" {...props} />;
}

export function ContentStack(props: Omit<StackProps, "gap">) {
  return <Stack gap="content" {...props} />;
}

export function SectionStack(props: Omit<StackProps, "gap">) {
  return <Stack gap="section" {...props} />;
}
