import type { ComponentPropsWithRef } from "react";

import clsx from "clsx";

import styles from "./layout.module.css";

export type ContainerSize = "page" | "wide" | "reading";

export type ContainerProps = ComponentPropsWithRef<"div"> & {
  size?: ContainerSize;
};

export function Container({
  className,
  size = "page",
  ...props
}: ContainerProps) {
  return (
    <div
      className={clsx(styles.container, className)}
      data-size={size}
      {...props}
    />
  );
}

export function PageContainer(props: Omit<ContainerProps, "size">) {
  return <Container size="page" {...props} />;
}

export function WideContainer(props: Omit<ContainerProps, "size">) {
  return <Container size="wide" {...props} />;
}

export function ReadingContainer(props: Omit<ContainerProps, "size">) {
  return <Container size="reading" {...props} />;
}
