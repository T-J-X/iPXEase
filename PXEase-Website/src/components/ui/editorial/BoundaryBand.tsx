import type { ComponentPropsWithRef, ReactNode } from "react";

import { clsx } from "clsx";

import styles from "./editorial.module.css";

export type BoundaryBandPurpose = "authority" | "decision" | "operation";

export type BoundaryBandProps = Omit<ComponentPropsWithRef<"dl">, "children"> & {
  "aria-label": string;
  children: ReactNode;
  purpose: BoundaryBandPurpose;
};

export function BoundaryBand({ children, className, purpose, ...props }: BoundaryBandProps) {
  return (
    <dl {...props} className={clsx(styles.boundaryBand, className)} data-purpose={purpose}>
      {children}
    </dl>
  );
}

export type BoundaryBandRowProps = ComponentPropsWithRef<"div">;

export function BoundaryBandRow({ className, ...props }: BoundaryBandRowProps) {
  return <div {...props} className={clsx(styles.boundaryRow, className)} />;
}

export type BoundaryBandTermProps = ComponentPropsWithRef<"dt">;

export function BoundaryBandTerm({ className, ...props }: BoundaryBandTermProps) {
  return <dt {...props} className={clsx(styles.boundaryTerm, className)} />;
}

export type BoundaryBandDetailProps = ComponentPropsWithRef<"dd">;

export function BoundaryBandDetail({ className, ...props }: BoundaryBandDetailProps) {
  return <dd {...props} className={clsx(styles.boundaryDetail, className)} />;
}
