"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";

import styles from "./account.module.css";

const ACCOUNT_LINKS = [
  { href: "/account", label: "Overview" },
  { href: "/account/profile", label: "Profile" },
  { href: "/account/licence", label: "Licence" },
  { href: "/account/devices", label: "Devices" },
  { href: "/account/downloads", label: "Downloads" },
  { href: "/account/billing", label: "Billing" },
  { href: "/account/security", label: "Security" },
  { href: "/account/organisation", label: "Organisation" },
] as const;

export function AccountNavigation() {
  const pathname = usePathname();

  return (
    <nav aria-label="Account sections" className={styles.accountNavigation}>
      <ul className={styles.navList}>
        {ACCOUNT_LINKS.map((item) => {
          const isCurrent =
            item.href === "/account"
              ? pathname === item.href
              : pathname === item.href || pathname.startsWith(`${item.href}/`);

          return (
            <li key={item.href}>
              <Link
                aria-current={isCurrent ? "page" : undefined}
                className={styles.navLink}
                href={item.href}
                prefetch={false}
              >
                {item.label}
              </Link>
            </li>
          );
        })}
      </ul>
    </nav>
  );
}
