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

function NavigationList({
  items,
  variant,
}: Readonly<{
  items: readonly NavigationItem[];
  variant: "primary" | "utility";
}>) {
  return (
    <ul className={styles[variant]}>
      {items.map((item) => (
        <li key={item.routeId}>
          <Link
            data-publication-gate={item.routeId === "download" ? "" : undefined}
            href={item.href}
            prefetch={false}
          >
            {item.label}
          </Link>
        </li>
      ))}
    </ul>
  );
}

function NavigationGroups() {
  return (
    <>
      <NavigationList items={primaryItems} variant="primary" />
      <NavigationList items={utilityItems} variant="utility" />
    </>
  );
}

export function SiteHeader() {
  return (
    <header className={styles.header} data-site-header>
      <div className={styles.inner}>
        <Link aria-label="IPXEase home" className={styles.brand} href={homeHref} prefetch={false}>
          <IPXEaseLockup />
        </Link>

        <nav aria-label="Primary" className={styles.desktopNavigation}>
          <NavigationGroups />
        </nav>

        <details className={styles.mobileNavigation}>
          <summary>
            <span>Menu</span>
            <span aria-hidden="true" className={styles.disclosureCue} />
          </summary>
          <nav aria-label="Site menu" className={styles.mobilePanel}>
            <NavigationGroups />
          </nav>
        </details>
      </div>
    </header>
  );
}
