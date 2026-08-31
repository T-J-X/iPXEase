import { Container } from "@/components/ui/Container";
import { ScrollingRail } from "@/components/site/ScrollingRail";

import styles from "./home-rails.module.css";

const FEATURES = [
  "Inspect source media",
  "Prepare managed material",
  "Build named boot profiles",
  "Keep router DHCP authority",
  "Seal an immutable generation",
  "Publish a bounded route",
  "Observe every handoff",
  "Stop and reconcile explicitly",
] as const;

export function HomeFeatureRail() {
  return (
    <section aria-labelledby="home-feature-rail-title" className={styles.featureSection}>
      <Container className={styles.featureIntroduction} size="wide">
        <p>One Native Control Room</p>
        <h2 id="home-feature-rail-title">From source media to observed outcome.</h2>
      </Container>

      <ScrollingRail className={styles.featureRail} label="IPXEase product features">
        {FEATURES.map((feature, index) => (
          <li className={styles.featureItem} key={feature}>
            <span aria-hidden="true">{String(index + 1).padStart(2, "0")}</span>
            <strong>{feature}</strong>
          </li>
        ))}
      </ScrollingRail>
    </section>
  );
}
