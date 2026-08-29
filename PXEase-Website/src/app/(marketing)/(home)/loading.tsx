import { Container } from "@/components/ui/Container";
import { homePageLoadingContent } from "@/content/home";

import styles from "@/components/marketing/home/home.module.css";

export default function Loading() {
  return (
    <main
      aria-busy="true"
      aria-labelledby="home-loading-title"
      className={styles.routeState}
      data-preserve-layout={
        homePageLoadingContent.preserveLayout ? "true" : undefined
      }
      id="main-content"
      tabIndex={-1}
    >
      <Container className={styles.routeStateInner}>
        <h1 className={styles.sectionTitle} id="home-loading-title">
          {homePageLoadingContent.label}
        </h1>
        <div aria-hidden="true" className={styles.loadingTrace}>
          <span />
          <span />
          <span />
          <span />
        </div>
      </Container>
    </main>
  );
}
