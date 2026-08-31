import type { ReactNode } from "react";

import { Container } from "@/components/ui/Container";
import { Scene, type ScenePurpose } from "@/components/ui/editorial/Scene";
import { Stack } from "@/components/ui/Stack";

import styles from "./trust-support-legal.module.css";

export type TrustSectionTone = "atmosphere" | "near-black" | "page";

export interface TrustSectionProps {
  readonly children: ReactNode;
  readonly id: string;
  readonly kicker: string;
  readonly purpose: ScenePurpose;
  readonly title: string;
  readonly tone: TrustSectionTone;
}

export function TrustSection({ children, id, kicker, purpose, title, tone }: TrustSectionProps) {
  const headingId = `${id}-heading`;
  const sceneTone = tone === "near-black" ? "near-black" : "atmosphere";

  return (
    <Scene
      aria-labelledby={headingId}
      className={styles.section}
      data-surface={tone}
      id={id}
      purpose={purpose}
      tone={sceneTone}
    >
      <Container>
        <Stack gap="content">
          <p className={styles.kicker}>{kicker}</p>
          <h2 className={styles.sectionHeading} id={headingId}>
            {title}
          </h2>
          {children}
        </Stack>
      </Container>
    </Scene>
  );
}
