// cspell:words lockup

import Link from "next/link";

import { IPXEaseLockup } from "@/components/brand/IPXEaseWordmark";
import {
  headerNavigation,
  resolveRoutePath,
  utilityNavigation,
  type RouteId,
} from "@/content/routes";

import styles from "./site-header.module.css";
import { SiteNavigation } from "./SiteNavigation";

interface NavigationItem {
  readonly href: string;
  readonly label: string;
  readonly routeId: RouteId;
}

function resolveNavigationItems(
  items: ReadonlyArray<{ readonly label: string; readonly routeId: RouteId }>,
): readonly NavigationItem[] {
  return items.map((item) => ({
    ...item,
    href: resolveRoutePath(item.routeId),
  }));
}

const primaryItems = resolveNavigationItems(headerNavigation);
const utilityItems = resolveNavigationItems(utilityNavigation);
const homeHref = resolveRoutePath("home");

export function SiteHeader() {
  return (
    <header className={styles.header} data-site-header>
      <div className={styles.inner}>
        <Link aria-label="IPXEase home" className={styles.brand} href={homeHref} prefetch={false}>
          <IPXEaseLockup />
        </Link>

        <SiteNavigation primaryItems={primaryItems} utilityItems={utilityItems} />
      </div>
    </header>
  );
}
