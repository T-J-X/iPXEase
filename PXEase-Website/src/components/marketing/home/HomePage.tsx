import type { ReactNode } from "react";

import type { HomePageModel } from "./home-page-model";
import { assertSafeHomePageModel } from "./home-page-model";
import { HomeHero } from "./HomeHero";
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
      data-marketing-route="home"
      id="main-content"
      tabIndex={-1}
    >
      <HomeHero
        hero={model.hero}
        preview={model.preview}
        release={model.release}
      />

      {bootSignal}

      <HomeProductTruths productTruths={model.productTruths} />
      <HomeWorkflowProof workflow={model.workflow} />
      <HomeUseCases useCases={model.useCases} />
      <HomePricingSummary pricing={model.pricing} />
      <HomeTrustProof proof={model.proof} />
      <HomeReleaseCta finalCta={model.finalCta} release={model.release} />
    </main>
  );
}
