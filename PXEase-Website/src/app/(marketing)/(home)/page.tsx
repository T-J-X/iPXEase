import type { Metadata } from "next";

import { AuthorityToClientMap } from "@/components/brand/AuthorityToClientMap";
import { BootSignalLoader } from "@/components/motion/BootSignalLoader";
import {
  BootSignalNarrative,
  type BootSignalTerminal,
} from "@/components/motion/BootSignalNarrative";
import { getHomePageModel } from "@/components/marketing/home/compose-home-page-model";
import {
  HomeHero,
  HomePreparedMediaComparison,
  HomeReleaseBoundary,
} from "@/components/marketing/home/HomeHero";
import { getRouteMetadata } from "@/content/seo";
import { getWorkflowStage } from "@/content/workflow";

import styles from "@/components/marketing/home/home.module.css";

const routeMetadata = getRouteMetadata("/");

function requireStyleClass(className: string | undefined): string {
  if (!className) {
    throw new Error("The Home Boot Signal theme class is unavailable.");
  }

  return className;
}

const bootSignalClassName = requireStyleClass(styles.bootSignal);
const bootSignalId = "boot-signal-narrative";
const stopReconcileSource = getWorkflowStage("diagnose-recover");
const stopReconcileTerminal = {
  description: stopReconcileSource.purpose,
  evidence: stopReconcileSource.evidence,
  evidenceLabel: "Evidence",
  id: "stop-reconcile",
  label: stopReconcileSource.title,
} satisfies BootSignalTerminal;

export const metadata: Metadata = {
  description: routeMetadata.description,
  openGraph: {
    description: routeMetadata.openGraph.description,
    title: routeMetadata.openGraph.title,
    type: routeMetadata.openGraph.type,
  },
  robots: routeMetadata.robots,
  title: { absolute: routeMetadata.title },
};

export function HomeRoute() {
  const model = getHomePageModel();

  return (
    <main
      className={styles.page}
      data-home-v2=""
      data-marketing-route="home"
      id="main-content"
      tabIndex={-1}
    >
      <HomeHero hero={model.hero} preview={model.preview} release={model.release} />

      <BootSignalNarrative
        id={bootSignalId}
        className={bootSignalClassName}
        eyebrow={model.bootSignal.eyebrow}
        hardwareContext={
          <AuthorityToClientMap
            className={styles.authorityMap}
            data-home-authority-layout="intrinsic"
            describedBy={`${bootSignalId}-summary`}
            hostContext="laptop"
            labelledBy={`${bootSignalId}-heading`}
            selectedRoute="windows"
          />
        }
        stages={model.bootSignal.stages}
        summary={model.bootSignal.summary}
        terminal={stopReconcileTerminal}
        title={model.bootSignal.title}
      />
      <BootSignalLoader rootId={bootSignalId} />

      <HomePreparedMediaComparison />
      <HomeReleaseBoundary finalCta={model.finalCta} release={model.release} />
    </main>
  );
}

export default HomeRoute;
