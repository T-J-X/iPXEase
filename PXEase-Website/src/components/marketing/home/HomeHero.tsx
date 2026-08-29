import { IPXEaseMark } from "@/components/brand/IPXEaseMark";
import { PacketLabel } from "@/components/brand/PacketLabel";
import { TopologyTrace } from "@/components/brand/TopologyTrace";
import { Container } from "@/components/ui/Container";
import { LinkButton } from "@/components/ui/LinkButton";
import { StatusLabel } from "@/components/ui/StatusLabel";

import type { HomePageModel } from "./home-page-model";
import { HomeProductPreview } from "./HomeProductPreview";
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

export function HomeHero({ hero, preview, release }: HomeHeroProps) {
  const primaryActionHref = release.primaryAction.href
    ? { href: release.primaryAction.href }
    : {};

  return (
    <section aria-labelledby="home-title" className={styles.hero}>
      <Container className={styles.heroContainer}>
        <div className={styles.heroCopy}>
          <PacketLabel className={styles.eyebrow}>{hero.eyebrow}</PacketLabel>
          <h1 className={styles.heroTitle} id="home-title">
            {hero.heading}
          </h1>
          <p className={styles.heroSummary}>{hero.summary}</p>

          <div
            className={styles.releaseTruth}
            aria-label="Current IPXEase release state"
          >
            <StatusLabel
              label={release.label}
              state={releaseLabelState[release.state]}
            />
            <p>{release.detail}</p>
          </div>

          <div className={styles.heroActions}>
            <LinkButton
              appearance="primary"
              disabled={release.primaryAction.disabled}
              {...primaryActionHref}
            >
              {release.primaryAction.label}
            </LinkButton>
            <a className={styles.textLink} href={hero.secondaryAction.href}>
              {hero.secondaryAction.label}
            </a>
          </div>
        </div>

        <div className={styles.heroSignalField} aria-hidden="true">
          <div className={styles.apertureMark}>
            <IPXEaseMark />
          </div>
          <TopologyTrace className={styles.apertureTrace} />
          <span className={styles.apertureCoordinate}>IF · 67/68</span>
        </div>

        <div className={styles.heroPreview}>
          <HomeProductPreview media={preview} />
        </div>
      </Container>
    </section>
  );
}
