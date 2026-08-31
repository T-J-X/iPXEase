// cspell:words lockup

import Link from "next/link";

import { IPXEaseLockup } from "@/components/brand/IPXEaseWordmark";
import { StatusLabel } from "@/components/ui/StatusLabel";
import { footerNavigation, resolveRoutePath } from "@/content/routes";

import styles from "./site-footer.module.css";

const navigationGroups = footerNavigation.map((group) => ({
  ...group,
  links: group.links.map((link) => ({
    ...link,
    href: resolveRoutePath(link.routeId),
  })),
}));

const homeHref = resolveRoutePath("home");
const downloadHref = resolveRoutePath("download");

export function SiteFooter() {
  return (
    <footer className={styles.footer} data-site-footer data-theme="dark">
      <div className={styles.frame}>
        <div className={styles.introduction}>
          <Link aria-label="IPXEase home" className={styles.brand} href={homeHref} prefetch={false}>
            <IPXEaseLockup />
          </Link>
          <p className={styles.statement}>
            Product information, availability evidence and legal notices for IPXEase.
          </p>
          <p className={styles.boundary}>Product · Help &amp; Trust · Legal</p>
        </div>

        <nav aria-label="Footer" className={styles.navigation}>
          {navigationGroups.map((group) => (
            <section
              aria-labelledby={`footer-${group.label.toLowerCase().replaceAll(/[^a-z]+/g, "-")}`}
              key={group.label}
            >
              <h2 id={`footer-${group.label.toLowerCase().replaceAll(/[^a-z]+/g, "-")}`}>
                {group.label}
              </h2>
              <ul>
                {group.links.map((link) => (
                  <li key={link.routeId}>
                    <Link href={link.href} prefetch={false}>
                      {link.label}
                    </Link>
                  </li>
                ))}
              </ul>
            </section>
          ))}
        </nav>

        <div className={styles.releaseBoundary}>
          <StatusLabel label="Release information" state="neutral" />
          <p>
            <Link href={downloadHref} prefetch={false}>
              Check current availability
            </Link>
          </p>
          <p className={styles.releaseDetail}>
            The Download page is the authority for public-release state and artifact evidence.
          </p>
        </div>
      </div>
    </footer>
  );
}
