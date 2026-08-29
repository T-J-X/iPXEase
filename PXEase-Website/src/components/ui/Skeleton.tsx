import type { ComponentPropsWithRef } from "react";

import clsx from "clsx";

import styles from "./feedback.module.css";

export type SkeletonShape = "text" | "block" | "circle";

export type SkeletonProps = ComponentPropsWithRef<"span"> & {
  shape?: SkeletonShape;
};

export function Skeleton({
  className,
  shape = "text",
  ...props
}: SkeletonProps) {
  return (
    <span
      {...props}
      aria-hidden="true"
      className={clsx(styles.skeleton, className)}
      data-shape={shape}
    />
  );
}

export function SkeletonText(props: Omit<SkeletonProps, "shape">) {
  return <Skeleton shape="text" {...props} />;
}

export function SkeletonBlock(props: Omit<SkeletonProps, "shape">) {
  return <Skeleton shape="block" {...props} />;
}

export function SkeletonCircle(props: Omit<SkeletonProps, "shape">) {
  return <Skeleton shape="circle" {...props} />;
}
