import type { ComponentPropsWithRef } from "react";

import { clsx } from "clsx";

import styles from "./layout.module.css";

export type DividerProps = ComponentPropsWithRef<"hr">;

export function Divider({ className, ...props }: DividerProps) {
  return <hr className={clsx(styles.divider, className)} {...props} />;
}
