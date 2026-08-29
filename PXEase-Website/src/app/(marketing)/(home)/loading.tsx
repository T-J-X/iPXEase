import { homePageLoadingContent } from "@/content/home";

import styles from "@/components/marketing/home/home.module.css";

import { HomeRoute } from "./page";

export default function Loading() {
  return (
    <>
      <output
        aria-live="polite"
        className={`ipx-sr-only ${styles.loadingAnnouncement}`}
        data-preserve-layout={homePageLoadingContent.preserveLayout ? "true" : undefined}
      >
        {homePageLoadingContent.label}
      </output>
      <HomeRoute />
    </>
  );
}
