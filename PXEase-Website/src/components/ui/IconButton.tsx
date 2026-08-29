import type { ComponentPropsWithRef, ReactNode } from "react";

import clsx from "clsx";

import styles from "./controls.module.css";

export type IconButtonProps = Omit<
  ComponentPropsWithRef<"button">,
  "aria-label" | "children"
> & {
  children: ReactNode;
  label: string;
};

export function IconButton({
  children,
  className,
  label,
  type = "button",
  ...props
}: IconButtonProps) {
  return (
    <button
      {...props}
      aria-label={label}
      className={clsx(styles.iconButton, className)}
      type={type}
    >
      {children}
    </button>
  );
}
