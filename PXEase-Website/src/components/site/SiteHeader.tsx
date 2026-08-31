import Image from "next/image";
import Link from "next/link";

import {
  headerNavigation,
  resolveRoutePath,
  utilityNavigation,
  type RouteId,
} from "@/content/routes";

import styles from "./site-header.module.css";
import { SiteHeaderFrame } from "./SiteHeaderFrame";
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
    <SiteHeaderFrame>
      <div className={styles.inner}>
        <Link aria-label="IPXEase home" className={styles.brand} href={homeHref} prefetch={false}>
          <Image
            alt=""
            aria-hidden="true"
            className={styles.brandImage}
            draggable={false}
            height={1199}
            loading="eager"
            sizes="3rem"
            src="/ipxease-navbar-logo.png"
            width={1312}
          />
        </Link>

        <SiteNavigation primaryItems={primaryItems} utilityItems={utilityItems} />
      </div>
    </SiteHeaderFrame>
  );
}
