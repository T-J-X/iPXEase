"use client";

import { PrimaryButton } from "@/components/ui/Button";
import { SecondaryLinkButton } from "@/components/ui/LinkButton";

import styles from "./commercial-experience.module.css";

export function CommercialRouteError({
  description,
  reset,
  title,
}: {
  description: string;
  reset: () => void;
  title: string;
}) {
  return (
    <main className={styles.routeState} id="main-content">
      <div className={styles.routeStateInner}>
        <p className={styles.eyebrow}>Temporary interruption</p>
        <h1>{title}</h1>
        <p>{description}</p>
        <div className={styles.planAction}>
          <PrimaryButton className={styles.actionControl} onClick={reset}>
            Try again
          </PrimaryButton>
          <SecondaryLinkButton href="/support">
            Visit support
          </SecondaryLinkButton>
        </div>
      </div>
    </main>
  );
}
