import Link from "next/link";

import type { RouteRecord } from "@/content/routes";

import styles from "./trust-support-legal.module.css";

export interface SupportDestination {
  readonly ctaLabel?: string;
  readonly description?: string;
  readonly route: RouteRecord;
  readonly title?: string;
}

export interface SupportRouteListProps {
  readonly destinations: readonly SupportDestination[];
}

export function SupportRouteList({ destinations }: SupportRouteListProps) {
  return (
    <ul className={styles.cardGrid}>
      {destinations.map(({ ctaLabel, description, route, title }) => (
        <li className={styles.card} key={route.id}>
          <p className={styles.kicker}>{title ?? route.label}</p>
          <p>{description ?? route.purpose}</p>
          <Link className={styles.cardLink} href={route.path}>
            {ctaLabel ?? `Open ${route.label.toLocaleLowerCase("en-GB")}`}
          </Link>
        </li>
      ))}
    </ul>
  );
}
