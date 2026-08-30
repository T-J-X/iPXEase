import type { Metadata } from "next";

import { BootSignalNarrative } from "@/components/motion/BootSignalNarrative";
import { HomeBootSignalAperture } from "@/components/marketing/home/HomeBootSignalAperture";
import { HomePage } from "@/components/marketing/home/HomePage";
import { HomeProductPreviewPanel } from "@/components/marketing/home/HomeProductPreview";
import { getHomePageModel } from "@/components/marketing/home/compose-home-page-model";
import { getRouteMetadata } from "@/content/seo";

import styles from "@/components/marketing/home/home.module.css";

const routeMetadata = getRouteMetadata("/");

function requireStyleClass(className: string | undefined): string {
  if (!className) {
    throw new Error("The Home Boot Signal theme class is unavailable.");
  }

  return className;
}

const bootSignalClassName = requireStyleClass(styles.bootSignal);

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

  const bootSignal = (
    <BootSignalNarrative
      className={bootSignalClassName}
      eyebrow={model.bootSignal.eyebrow}
      productMedia={
        <HomeProductPreviewPanel
          headingLevel="h3"
          media={model.preview}
          titleId="home-boot-signal-product-title"
        />
      }
      productMediaLayout="intrinsic"
      productMediaCaption={model.preview.longDescription}
      signalAperture={<HomeBootSignalAperture />}
      stages={model.bootSignal.stages}
      summary={model.bootSignal.summary}
      title={model.bootSignal.title}
    />
  );

  return <HomePage bootSignal={bootSignal} model={model} />;
}

export default HomeRoute;
