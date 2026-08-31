import type { ComponentPropsWithRef } from "react";

import { clsx } from "clsx";

import styles from "./layout.module.css";

export type ClusterProps = ComponentPropsWithRef<"div"> & {
  align?: "start" | "center" | "end";
  gap?: "compact" | "control" | "content";
  justify?: "start" | "between" | "end";
};

export function Cluster({
  align = "center",
  className,
  gap = "control",
  justify = "start",
  ...props
}: ClusterProps) {
  return (
    <div
      className={clsx(styles.cluster, className)}
      data-align={align}
      data-gap={gap}
      data-justify={justify}
      {...props}
    />
  );
}
