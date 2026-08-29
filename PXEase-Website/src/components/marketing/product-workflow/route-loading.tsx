import type { ReactNode } from "react";

import styles from "./product-workflow.module.css";

type RouteLoadingProps = Readonly<{
  children: ReactNode;
  routeLabel: string;
}>;

export function RouteLoading({ children, routeLabel }: RouteLoadingProps) {
  return (
    <>
      <output className={styles.routeLoadingStatus} aria-live="polite">
        Refreshing reviewed {routeLabel} evidence…
      </output>
      {children}
    </>
  );
}
