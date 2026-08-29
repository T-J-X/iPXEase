import type { ComponentPropsWithRef } from "react";

import clsx from "clsx";

import styles from "./layout.module.css";

export type GridLayout = "auto" | "split" | "editorial" | "records";

export type GridProps = ComponentPropsWithRef<"div"> & {
  layout?: GridLayout;
};

export function Grid({ className, layout = "auto", ...props }: GridProps) {
  return (
    <div
      className={clsx(styles.grid, className)}
      data-layout={layout}
      {...props}
    />
  );
}

export function EditorialGrid(props: Omit<GridProps, "layout">) {
  return <Grid layout="editorial" {...props} />;
}

export function SplitGrid(props: Omit<GridProps, "layout">) {
  return <Grid layout="split" {...props} />;
}

export function RecordGrid(props: Omit<GridProps, "layout">) {
  return <Grid layout="records" {...props} />;
}

export function AutoGrid(props: Omit<GridProps, "layout">) {
  return <Grid layout="auto" {...props} />;
}
