"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { useEffect, useRef, type MouseEvent as ReactMouseEvent } from "react";

import type { RouteId } from "@/content/routes";

import styles from "./site-header.module.css";

interface NavigationItem {
  readonly href: string;
  readonly label: string;
  readonly routeId: RouteId;
}

interface SiteNavigationProps {
  readonly primaryItems: readonly NavigationItem[];
  readonly utilityItems: readonly NavigationItem[];
}

function isCurrentRoute(pathname: string, href: string): boolean {
  return pathname === href || (href !== "/" && pathname.startsWith(`${href}/`));
}

function NavigationList({
  items,
  onNavigate,
  pathname,
  variant,
}: Readonly<{
  items: readonly NavigationItem[];
  onNavigate?: (event: ReactMouseEvent<HTMLAnchorElement>) => void;
  pathname: string;
  variant: "primary" | "utility";
}>) {
  return (
    <ul className={styles[variant]}>
      {items.map((item) => {
        const isCurrent = isCurrentRoute(pathname, item.href);

        return (
          <li key={item.routeId}>
            <Link
              aria-current={isCurrent ? "page" : undefined}
              data-publication-gate={item.routeId === "download" ? "" : undefined}
              href={item.href}
              prefetch={false}
              {...(onNavigate ? { onClick: onNavigate } : {})}
            >
              {item.label}
            </Link>
          </li>
        );
      })}
    </ul>
  );
}

function NavigationGroups({
  onNavigate,
  pathname,
  primaryItems,
  utilityItems,
}: SiteNavigationProps &
  Readonly<{
    onNavigate?: (event: ReactMouseEvent<HTMLAnchorElement>) => void;
    pathname: string;
  }>) {
  return (
    <>
      <NavigationList
        items={primaryItems}
        pathname={pathname}
        variant="primary"
        {...(onNavigate ? { onNavigate } : {})}
      />
      <NavigationList
        items={utilityItems}
        pathname={pathname}
        variant="utility"
        {...(onNavigate ? { onNavigate } : {})}
      />
    </>
  );
}

export function SiteNavigation({ primaryItems, utilityItems }: SiteNavigationProps) {
  const pathname = usePathname();
  const previousPathnameRef = useRef(pathname);
  const mobileDetailsRef = useRef<HTMLDetailsElement>(null);
  const mobileSummaryRef = useRef<HTMLElement>(null);

  useEffect(() => {
    if (previousPathnameRef.current === pathname) return;
    previousPathnameRef.current = pathname;

    if (mobileDetailsRef.current) {
      mobileDetailsRef.current.open = false;
    }
  }, [pathname]);

  function closeMobileNavigation(event: ReactMouseEvent<HTMLAnchorElement>) {
    if (
      event.defaultPrevented ||
      event.button !== 0 ||
      event.altKey ||
      event.ctrlKey ||
      event.metaKey ||
      event.shiftKey
    ) {
      return;
    }

    const details = mobileDetailsRef.current;
    if (!details?.open) return;

    details.open = false;
    mobileSummaryRef.current?.focus({ preventScroll: true });
  }

  return (
    <>
      <nav aria-label="Primary" className={styles.desktopNavigation}>
        <NavigationGroups
          pathname={pathname}
          primaryItems={primaryItems}
          utilityItems={utilityItems}
        />
      </nav>

      <details className={styles.mobileNavigation} ref={mobileDetailsRef}>
        <summary aria-label="Site menu" ref={mobileSummaryRef}>
          <span className={styles.menuLabel}>Menu</span>
          <span aria-hidden="true" className={styles.menuIcon}>
            <span />
            <span />
            <span />
          </span>
        </summary>
        <nav aria-label="Site menu" className={styles.mobilePanel}>
          <NavigationGroups
            onNavigate={closeMobileNavigation}
            pathname={pathname}
            primaryItems={primaryItems}
            utilityItems={utilityItems}
          />
        </nav>
      </details>
    </>
  );
}
