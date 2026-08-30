import { Container } from "@/components/ui/Container";
import { LinkButton } from "@/components/ui/LinkButton";
import { StatusLabel } from "@/components/ui/StatusLabel";
import { homePageContent, homeProofSequence } from "@/content/home";
import { resolveRoutePath } from "@/content/routes";

import type { HomePageModel } from "./home-page-model";
import styles from "./home.module.css";

interface HomeHeroProps {
  readonly hero: HomePageModel["hero"];
  readonly preview: HomePageModel["preview"];
  readonly release: HomePageModel["release"];
}

interface HomeReleaseBoundaryProps {
  readonly finalCta: HomePageModel["finalCta"];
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

const primaryActionHref = resolveRoutePath(homePageContent.primaryCta.routeId);
const secondaryActionHref = resolveRoutePath(homePageContent.secondaryCta.routeId);

function requireHomeTruth(claimId: string): string {
  const item = homeProofSequence.find((truth) => truth.claimIds.includes(claimId));
  if (!item) {
    throw new Error(`Home requires reviewed copy for ${claimId}.`);
  }

  return item.text;
}

const reusableMediaTruth = requireHomeTruth("claim-managed-media-profile-reuse");
const evidenceStateTruth = requireHomeTruth("claim-state-separation");

export function HomeHero({ hero, release }: HomeHeroProps) {
  return (
    <section aria-labelledby="home-title" className={styles.hero}>
      <Container className={styles.heroContainer} size="wide">
        <div className={styles.heroCopy}>
          <div className={styles.heroTopline}>
            <p className={styles.eyebrow}>{hero.eyebrow}</p>
            <div aria-label="Current IPXEase release state" className={styles.releaseStatus}>
              <StatusLabel label={release.label} state={releaseLabelState[release.state]} />
            </div>
          </div>
          <h1 className={styles.heroTitle} id="home-title">
            {hero.heading}
          </h1>
          <p className={styles.heroDefinition}>
            Swift-native Mac GUI/control plane for Windows + Linux network boot.
          </p>

          <div className={styles.heroActions}>
            <LinkButton appearance="primary" href={primaryActionHref}>
              {homePageContent.primaryCta.label}
            </LinkButton>
            <LinkButton appearance="secondary" href={secondaryActionHref}>
              {homePageContent.secondaryCta.label}
            </LinkButton>
          </div>

          <p className={styles.heroSummary}>
            The Mac hosts. Your router keeps DHCP leases. One BIOS or UEFI x86 PC follows one
            admitted route.
          </p>

          <p className={styles.releaseDetail}>{release.detail}</p>
        </div>

        <span aria-hidden="true" className={styles.heroSignalField} data-home-hero-signal="" />
      </Container>
    </section>
  );
}

export function HomePreparedMediaComparison() {
  return (
    <section aria-labelledby="prepared-media-title" className={styles.comparisonSection}>
      <Container className={styles.comparisonContainer} size="wide">
        <div className={styles.comparisonIntroduction}>
          <p className={styles.eyebrow}>A shorter repeat path</p>
          <h2 className={styles.comparisonTitle} id="prepared-media-title">
            Keep the prepared path. Leave the USB loop behind.
          </h2>
          <p className={styles.comparisonSummary}>{reusableMediaTruth}</p>
        </div>

        <div className={styles.comparisonBands}>
          <article aria-labelledby="removable-media-title" className={styles.comparisonBand}>
            <div className={styles.comparisonBandHeading}>
              <p className={styles.comparisonIndex}>01</p>
              <h3 id="removable-media-title">Removable-media loop</h3>
            </div>
            <ol className={styles.comparisonSteps}>
              <li>
                <strong>Write</strong>
                <span>Put the installer on removable media.</span>
              </li>
              <li>
                <strong>Carry</strong>
                <span>Move that media to the intended x86 PC.</span>
              </li>
              <li>
                <strong>Boot</strong>
                <span>Select the removable-media path on that PC.</span>
              </li>
              <li>
                <strong>Repeat</strong>
                <span>Rewrite the installer when the prepared path changes.</span>
              </li>
            </ol>
          </article>

          <article aria-labelledby="network-publication-title" className={styles.comparisonBand}>
            <div className={styles.comparisonBandHeading}>
              <p className={styles.comparisonIndex}>02</p>
              <h3 id="network-publication-title">Bounded network publication</h3>
            </div>
            <ol className={styles.comparisonSteps}>
              <li>
                <strong>Prepare</strong>
                <span>Keep current managed material with its reviewed profile.</span>
              </li>
              <li>
                <strong>Publish and Start</strong>
                <span>Admit one firmware-bounded route, then start deliberately.</span>
              </li>
              <li>
                <strong>Observe</strong>
                <span>{evidenceStateTruth}</span>
              </li>
              <li>
                <strong>Stop and reconcile</strong>
                <span>{homePageContent.hero.supportingTruth}</span>
              </li>
            </ol>
          </article>
        </div>
      </Container>
    </section>
  );
}

export function HomeReleaseBoundary({ finalCta, release }: HomeReleaseBoundaryProps) {
  return (
    <section aria-labelledby="release-boundary-title" className={styles.releaseBoundarySection}>
      <Container className={styles.releaseBoundary} size="wide">
        <div>
          <p className={styles.eyebrow}>Current release boundary</p>
          <h2 className={styles.releaseBoundaryTitle} id="release-boundary-title">
            {finalCta.heading}
          </h2>
        </div>
        <div className={styles.releaseBoundaryDetail}>
          <StatusLabel label={release.label} state={releaseLabelState[release.state]} />
          <p>{finalCta.summary}</p>
        </div>
      </Container>
    </section>
  );
}
