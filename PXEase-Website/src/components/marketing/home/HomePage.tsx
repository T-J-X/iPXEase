import type { ReactNode } from "react";

import type { HomePageModel } from "./home-page-model";
import { assertSafeHomePageModel } from "./home-page-model";
import { HomeFeatureRail } from "./HomeFeatureRail";
import { HomeHero, HomePreparedMediaComparison } from "./HomeHero";
import { HomeOperatingSystemRail } from "./HomeOperatingSystemRail";
import {
  HomePricingSummary,
  HomeProductTruths,
  HomeReleaseCta,
  HomeTrustProof,
  HomeUseCases,
  HomeWorkflowProof,
} from "./HomeSections";
import styles from "./home.module.css";

interface HomePageProps {
  readonly bootSignal: ReactNode;
  readonly model: HomePageModel;
}

export function HomePage({ bootSignal, model }: HomePageProps) {
  assertSafeHomePageModel(model);

  return (
    <main
      className={styles.page}
      data-home-v3=""
      data-marketing-route="home"
      id="main-content"
      tabIndex={-1}
    >
      <HomeHero hero={model.hero} preview={model.preview} release={model.release} />
      <HomeOperatingSystemRail />

      <HomeUseCases useCases={model.useCases} />
      <HomeProductTruths productTruths={model.productTruths} />
      <HomeFeatureRail />
      <HomeWorkflowProof workflow={model.workflow} />
      <HomePreparedMediaComparison />
      {bootSignal}
      <HomeTrustProof />
      <HomePricingSummary pricing={model.pricing} />
      <HomeReleaseCta finalCta={model.finalCta} proof={model.proof} release={model.release} />
    </main>
  );
}
