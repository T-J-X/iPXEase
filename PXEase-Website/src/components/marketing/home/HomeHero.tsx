import { Container } from "@/components/ui/Container";
import { LinkButton } from "@/components/ui/LinkButton";
import { StatusLabel } from "@/components/ui/StatusLabel";
import { homeBuyerJourneyContent, homePageContent } from "@/content/home";
import { resolveRoutePath } from "@/content/routes";

import type { HomePageModel } from "./home-page-model";
import { HomeProductPreviewPanel } from "./HomeProductPreview";
import { HomeReleaseAction } from "./HomeReleaseAction";
import styles from "./home.module.css";

interface HomeHeroProps {
  readonly hero: HomePageModel["hero"];
  readonly preview: HomePageModel["preview"];
  readonly release: HomePageModel["release"];
}

const releaseLabelState: Record<
  HomePageModel["release"]["state"],
  "neutral" | "signal" | "success" | "warning" | "danger"
> = {
  available: "success",
  paused: "warning",
  prelaunch: "neutral",
  private_beta: "signal",
  public_trial: "signal",
  recalled: "danger",
};

const workflowHref = resolveRoutePath(homePageContent.primaryCta.routeId);

export function HomeHero({ hero, preview, release }: HomeHeroProps) {
  return (
    <section aria-labelledby="home-title" className={styles.hero}>
      <Container className={styles.heroContainer} size="wide">
        <div className={styles.heroCopy}>
          <div className={styles.heroTopline}>
            <p className={styles.eyebrow}>{homeBuyerJourneyContent.hero.eyebrow}</p>
            <div aria-label="Current IPXEase release state" className={styles.releaseStatus}>
              <StatusLabel label={release.label} state={releaseLabelState[release.state]} />
            </div>
          </div>

          <h1 className={styles.heroTitle} id="home-title">
            {hero.heading}
          </h1>
          <p className={styles.heroDefinition}>{homeBuyerJourneyContent.hero.definition}</p>

          <div className={styles.heroActions}>
            <HomeReleaseAction action={release.primaryAction} />
            <LinkButton appearance="secondary" href={workflowHref}>
              {homePageContent.primaryCta.label}
            </LinkButton>
          </div>

          <p className={styles.heroSummary}>{homeBuyerJourneyContent.hero.summary}</p>

          <ul aria-label="Product boundaries" className={styles.heroFacts}>
            {homeBuyerJourneyContent.hero.facts.map((fact) => (
              <li key={fact}>{fact}</li>
            ))}
          </ul>
        </div>

        <figure
          className={styles.heroPreview}
          data-home-product-preview=""
          data-home-screenshot-slot=""
          id="live-route"
        >
          <HomeProductPreviewPanel
            headingLevel="h2"
            media={preview}
            titleId="home-product-preview-title"
          />
          <figcaption>{preview.longDescription}</figcaption>
        </figure>
      </Container>
    </section>
  );
}

export function HomePreparedMediaComparison() {
  const content = homeBuyerJourneyContent.gates;

  return (
    <section aria-labelledby="prepared-media-title" className={styles.comparisonSection}>
      <Container className={styles.comparisonContainer} size="wide">
        <div className={styles.comparisonIntroduction}>
          <p className={styles.eyebrow}>{content.eyebrow}</p>
          <h2 className={styles.sectionTitle} id="prepared-media-title">
            {content.heading}
          </h2>
          <p className={styles.sectionSummary}>{content.summary}</p>
        </div>

        <div className={styles.comparisonFrame}>
          <article aria-labelledby="removable-media-title" className={styles.comparisonBand}>
            <header className={styles.comparisonBandHeading}>
              <span aria-hidden="true" className={styles.comparisonMark}>
                Loop
              </span>
              <h3 id="removable-media-title">{content.adHocHeading}</h3>
            </header>
            <ol className={styles.comparisonSteps}>
              {content.adHocSteps.map((step) => (
                <li key={step}>{step}</li>
              ))}
            </ol>
          </article>

          <article aria-labelledby="network-publication-title" className={styles.comparisonBand}>
            <header className={styles.comparisonBandHeading}>
              <span aria-hidden="true" className={styles.comparisonMark}>
                Route
              </span>
              <h3 id="network-publication-title">{content.managedHeading}</h3>
            </header>
            <ol className={styles.comparisonSteps}>
              {content.managedSteps.map((step) => (
                <li key={step}>{step}</li>
              ))}
            </ol>
          </article>
        </div>
      </Container>
    </section>
  );
}
