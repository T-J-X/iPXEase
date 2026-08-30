"use client";

import Link from "next/link";

import { PrimaryButton } from "@/components/ui/Button";

import styles from "./product-workflow.module.css";

type RouteErrorProps = Readonly<{
  error: Error & { digest?: string };
  reset: () => void;
  routeLabel: string;
  recoveryHref: string;
  recoveryLabel: string;
}>;

export function RouteError(props: RouteErrorProps) {
  return (
    <main className={styles.routeError} id="main-content" role="alert" tabIndex={-1}>
      <p className={styles.eyebrow}>The evidence route failed safely</p>
      <h1>{props.routeLabel} is temporarily unavailable</h1>
      <p>
        No product claim has been substituted. Retry the reviewed route or use a current support
        path.
      </p>
      <div className={styles.errorActions}>
        <PrimaryButton type="button" onClick={props.reset}>
          Retry this route
        </PrimaryButton>
        <Link href={props.recoveryHref}>{props.recoveryLabel}</Link>
      </div>
    </main>
  );
}
