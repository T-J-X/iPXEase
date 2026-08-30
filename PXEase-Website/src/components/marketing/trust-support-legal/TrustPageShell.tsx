import type { ReactNode } from "react";

import { Container } from "@/components/ui/Container";
import { Stack } from "@/components/ui/Stack";
import { StatusLabel, type StatusState } from "@/components/ui/StatusLabel";

import styles from "./trust-support-legal.module.css";

export interface TrustPageShellProps {
  readonly children: ReactNode;
  readonly eyebrow: string;
  readonly intro: string;
  readonly statusDetail?: string;
  readonly statusLabel?: string;
  readonly statusRole?: "publication" | "status";
  readonly statusState?: StatusState;
  readonly title: string;
}

export function TrustPageShell({
  children,
  eyebrow,
  intro,
  statusDetail,
  statusLabel,
  statusRole = "status",
  statusState = "neutral",
  title,
}: TrustPageShellProps) {
  return (
    <main className={styles.page} id="main-content" tabIndex={-1}>
      <header className={styles.hero} data-theme="dark">
        <Container>
          <div className={styles.heroGrid}>
            <Stack gap="content">
              <p className={styles.eyebrow}>{eyebrow}</p>
              <h1 className={styles.title}>{title}</h1>
              <p className={styles.intro}>{intro}</p>
            </Stack>
            {statusLabel ? (
              <StatusLabel
                className={styles.heroStatus}
                data-role={statusRole}
                detail={statusDetail}
                label={statusLabel}
                state={statusState}
              />
            ) : null}
          </div>
        </Container>
      </header>
      <div className={styles.body}>{children}</div>
    </main>
  );
}
