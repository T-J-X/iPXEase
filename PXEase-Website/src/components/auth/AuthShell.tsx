import type { ReactNode } from "react";

import styles from "./auth-shell.module.css";

type AuthShellProps = {
  eyebrow: string;
  title: string;
  introduction: string;
  children: ReactNode;
  footer?: ReactNode;
};

const signInPath = [
  ["Passkey", "Recommended when it’s available on this device"],
  ["Password", "Interoperable fallback with password-manager support"],
  ["Recovery", "A separate route when a usual factor is unavailable"],
] as const;

export function AuthShell({ eyebrow, title, introduction, children, footer }: AuthShellProps) {
  return (
    <main id="main-content" className={styles.page} tabIndex={-1}>
      <div className={styles.canvas}>
        <section className={styles.workspace} aria-labelledby="auth-title">
          <header className={styles.header}>
            <p className={styles.eyebrow}>{eyebrow}</p>
            <h1 id="auth-title">{title}</h1>
            <p className={styles.introduction}>{introduction}</p>
          </header>

          <div className={styles.formRegion}>{children}</div>
          {footer ? <footer className={styles.footer}>{footer}</footer> : null}
        </section>

        <aside className={styles.context} aria-labelledby="auth-path-title">
          <div className={styles.contextContent}>
            <p className={styles.packetLabel}>SECURITY &amp; RECOVERY</p>
            <h2 id="auth-path-title">Choose the route that works for you</h2>
            <ol className={styles.pathList}>
              {signInPath.map(([label, detail]) => (
                <li key={label}>
                  <strong>{label}</strong>
                  <span>{detail}</span>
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
