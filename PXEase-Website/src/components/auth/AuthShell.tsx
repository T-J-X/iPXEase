import Link from "next/link";
import type { ReactNode } from "react";

import { IPXEaseMark } from "@/components/brand/IPXEaseMark";
import { TopologyTrace } from "@/components/brand/TopologyTrace";

import styles from "./auth-shell.module.css";

type AuthShellProps = {
  eyebrow: string;
  title: string;
  introduction: string;
  children: ReactNode;
  footer?: ReactNode;
};

const signInPath = [
  ["01", "Passkey", "Recommended when it’s available on this device"],
  ["02", "Password", "Interoperable fallback with password-manager support"],
  ["03", "Recovery", "A separate route when a usual factor is unavailable"],
] as const;

export function AuthShell({
  eyebrow,
  title,
  introduction,
  children,
  footer,
}: AuthShellProps) {
  return (
    <main id="main-content" className={styles.page} tabIndex={-1}>
      <div className={styles.canvas}>
        <section className={styles.workspace} aria-labelledby="auth-title">
          <Link className={styles.brandLink} href="/" aria-label="IPXEase home">
            <span className={styles.mark} aria-hidden="true">
              <IPXEaseMark />
            </span>
            <span>IPXEase</span>
          </Link>

          <header className={styles.header}>
            <p className={styles.eyebrow}>{eyebrow}</p>
            <h1 id="auth-title">{title}</h1>
            <p className={styles.introduction}>{introduction}</p>
          </header>

          <div className={styles.formRegion}>{children}</div>
          {footer ? <footer className={styles.footer}>{footer}</footer> : null}
        </section>

        <aside className={styles.evidence} aria-labelledby="auth-path-title">
          <div className={styles.trace} aria-hidden="true">
            <TopologyTrace />
          </div>
          <div className={styles.evidenceContent}>
            <p className={styles.packetLabel}>ACCOUNT / AUTH PATH</p>
            <h2 id="auth-path-title">Choose the route that works for you</h2>
            <ol className={styles.pathList}>
              {signInPath.map(([index, label, detail]) => (
                <li key={index}>
                  <span className={styles.pathIndex}>{index}</span>
                  <span>
                    <strong>{label}</strong>
                    <small>{detail}</small>
                  </span>
                </li>
              ))}
            </ol>
            <p className={styles.boundaryNote}>
              Account actions don’t start IPXEase or change your network.
            </p>
          </div>
        </aside>
      </div>
    </main>
  );
}
