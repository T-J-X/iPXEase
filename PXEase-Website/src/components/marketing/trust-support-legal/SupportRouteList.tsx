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
    <ul className={styles.routeDirectory}>
      {destinations.map(({ ctaLabel, description, route, title }) => (
        <li className={styles.routeDirectoryRow} key={route.id}>
          <div className={styles.routeDirectoryCopy}>
            <p className={styles.routeDirectoryTitle}>{title ?? route.label}</p>
            <p>{description ?? route.purpose}</p>
          </div>
          <Link className={styles.routeDirectoryLink} href={route.path}>
            <span>{ctaLabel ?? `Open ${route.label.toLocaleLowerCase("en-GB")}`}</span>
            <span aria-hidden="true">→</span>
          </Link>
        </li>
      ))}
    </ul>
  );
}
