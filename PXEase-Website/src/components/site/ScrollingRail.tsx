import { clsx } from "clsx";
import type { ReactNode } from "react";

import styles from "./scrolling-rail.module.css";

interface ScrollingRailProps {
  readonly children: ReactNode;
  readonly className?: string | undefined;
  readonly label: string;
  readonly speed?: "leisurely" | "steady";
}

export function ScrollingRail({
  children,
  className,
  label,
  speed = "steady",
}: ScrollingRailProps) {
  return (
    <div className={clsx(styles.rail, className)} data-scrolling-rail="" data-speed={speed}>
      <section aria-label={`${label} rail`} className={styles.viewport}>
        <div className={styles.track}>
          <ul aria-label={label} className={styles.set}>
            {children}
          </ul>
          <ul aria-hidden="true" className={clsx(styles.set, styles.duplicate)}>
            {children}
          </ul>
        </div>
      </section>
    </div>
  );
}
