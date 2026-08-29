"use client";

import { useEffect, useState, type ComponentType } from "react";

import type { HomeErrorRecoveryProps } from "@/components/marketing/home/HomeErrorRecovery";
import styles from "@/components/marketing/home/home.module.css";

interface HomeErrorProps {
  readonly error: Error & { readonly digest?: string };
  readonly reset: () => void;
}

type RecoveryState =
  | { readonly status: "loading" }
  | { readonly component: ComponentType<HomeErrorRecoveryProps>; readonly status: "ready" }
  | { readonly status: "unavailable" };

export default function HomeError({ reset }: HomeErrorProps) {
  const [recovery, setRecovery] = useState<RecoveryState>({ status: "loading" });

  useEffect(() => {
    let isCurrent = true;

    import("@/components/marketing/home/HomeErrorRecovery")
      .then(({ HomeErrorRecovery }) => {
        if (isCurrent) {
          setRecovery({ component: HomeErrorRecovery, status: "ready" });
        }
      })
      .catch(() => {
        if (isCurrent) {
          setRecovery({ status: "unavailable" });
        }
      });

    return () => {
      isCurrent = false;
    };
  }, []);

  if (recovery.status === "ready") {
    const Recovery = recovery.component;
    return <Recovery reset={reset} />;
  }

  const unavailable = recovery.status === "unavailable";

  return (
    <main
      aria-busy={unavailable ? undefined : "true"}
      aria-labelledby="home-error-loader-title"
      className={styles.routeState}
      id="main-content"
      tabIndex={-1}
    >
      <div className={styles.routeStateInner}>
        <h1 className={styles.sectionTitle} id="home-error-loader-title">
          {unavailable ? "Recovery options could not load" : "Preparing recovery options…"}
        </h1>
        {unavailable ? (
          <p className={styles.sectionSummary} role="alert">
            Reload the Home page to try again.
          </p>
        ) : null}
        <div className={styles.routeStateActions}>
          {unavailable ? (
            <button
              className={styles.retryButton}
              onClick={() => window.location.reload()}
              type="button"
            >
              Reload Home
            </button>
          ) : null}
        </div>
      </div>
    </main>
  );
}
