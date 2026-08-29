"use client";

import { homePageErrorContent } from "@/content/home";
import { getRoute, resolveRoutePath } from "@/content/routes";

import styles from "@/components/marketing/home/home.module.css";

interface HomeErrorProps {
  readonly error: Error & { readonly digest?: string };
  readonly reset: () => void;
}

const fallbackRoute = getRoute(homePageErrorContent.fallbackRouteId);
const fallbackHref = resolveRoutePath(fallbackRoute.id);

export default function HomeError({ reset }: HomeErrorProps) {
  return (
    <main
      aria-labelledby="home-error-title"
      className={styles.routeState}
      id="main-content"
      tabIndex={-1}
    >
      <div className={styles.routeStateInner}>
        <h1 className={styles.sectionTitle} id="home-error-title">
          {homePageErrorContent.heading}
        </h1>
        <p className={styles.sectionSummary} role="alert">
          {homePageErrorContent.body}
        </p>
        <div className={styles.routeStateActions}>
          <button className={styles.retryButton} onClick={reset} type="button">
            {homePageErrorContent.retryLabel}
          </button>
          <a className={styles.textLink} href={fallbackHref}>
            {fallbackRoute.label}
          </a>
        </div>
      </div>
    </main>
  );
}
