import {
  createRouteMetadata,
  EvidenceLedger,
  SectionIndex,
  SupportRouteList,
  TrustPageShell,
} from "@/components/marketing/trust-support-legal";
import { WarningNotice } from "@/components/ui/Notice";
import { Stack } from "@/components/ui/Stack";
import { selectClaimDisclosuresForRoute, selectVerifiedClaimsForRoute } from "@/content/claims";
import { currentReleaseState } from "@/content/releases";
import { getRoute } from "@/content/routes";
import { supportFaq, supportIndexContent } from "@/content/support";

import styles from "@/components/marketing/trust-support-legal/trust-support-legal.module.css";

// cspell:ignore lede

export const metadata = createRouteMetadata("support");

const CONTENTS = [
  { id: "choose-a-path", label: "Choose a path" },
  { id: "self-service", label: "Self-service boundaries" },
  { id: "current-state", label: "Current product state" },
  { id: "questions", label: "Common questions" },
  { id: "contact", label: "Contact" },
] as const;

export default function SupportPage() {
  const now = new Date();
  const verified = selectVerifiedClaimsForRoute("support", now);
  const limitations = selectClaimDisclosuresForRoute("support", now);
  const destinations = supportIndexContent.routes.map((destination) => ({
    route: getRoute(destination.routeId),
    title: destination.title,
    description: destination.body,
    ctaLabel: destination.ctaLabel,
  }));

  return (
    <TrustPageShell
      eyebrow={supportIndexContent.eyebrow}
      intro={supportIndexContent.summary}
      statusDetail="No support response time is approved"
      statusLabel="Self-service first"
      statusState="signal"
      title={supportIndexContent.headline}
    >
      <Stack gap="section">
        <SectionIndex items={CONTENTS} />

        <section className={styles.section} id="choose-a-path">
          <Stack gap="content">
            <p className={styles.kicker}>Route by responsibility</p>
            <h2 className={styles.sectionHeading}>Choose the narrowest path</h2>
            <SupportRouteList destinations={destinations} />
          </Stack>
        </section>

        <section className={styles.section} id="self-service">
          <Stack gap="content">
            <p className={styles.kicker}>Safe recovery</p>
            <h2 className={styles.sectionHeading}>Keep sensitive actions in the account</h2>
            <ul className={styles.plainList}>
              <li>
                Use password recovery for sign-in trouble; do not post account secrets in a support
                message.
              </li>
              <li>
                Reveal or rotate a licence only through the authorised account route after its
                required fresh authentication.
              </li>
              <li>
                Review device labels in the account before requesting a deactivation or recovery
                action.
              </li>
              <li>
                Check the public release record before treating a local development package as a
                supported download.
              </li>
            </ul>
            <EvidenceLedger availability="available" claims={verified} />
          </Stack>
        </section>

        <section className={styles.section} id="current-state">
          <Stack gap="content">
            <p className={styles.kicker}>Evidence state</p>
            <h2 className={styles.sectionHeading}>Prelaunch means prelaunch</h2>
            <WarningNotice title={`Current release state: ${currentReleaseState.state}`}>
              <span>{supportIndexContent.releaseNotice}</span>
            </WarningNotice>
            <EvidenceLedger availability="unavailable" claims={limitations} />
          </Stack>
        </section>

        <section className={styles.section} id="questions">
          <Stack gap="content">
            <p className={styles.kicker}>Current answers</p>
            <h2 className={styles.sectionHeading}>Common questions</h2>
            <ul className={styles.cardGrid}>
              {supportFaq.map((item) => {
                const answerRoute = getRoute(item.routeId);
                return (
                  <li className={styles.card} key={item.id}>
                    <h3 className={styles.subheading}>{item.question}</h3>
                    <p>{item.answer}</p>
                    <Link className={styles.cardLink} href={answerRoute.path}>
                      Open {answerRoute.label.toLocaleLowerCase("en-GB")}
                    </Link>
                  </li>
                );
              })}
            </ul>
          </Stack>
        </section>

        <section className={styles.section} id="contact">
          <Stack gap="content">
            <p className={styles.kicker}>Bounded contact</p>
            <h2 className={styles.sectionHeading}>Contact only when self-service does not fit</h2>
            <p className={styles.lede}>
              The contact page explains what can be collected and stays closed until privacy and
              delivery prerequisites are approved. It does not expose whether an account,
              organisation, purchase, licence, or case exists.
            </p>
            <Link className={styles.cardLink} href="/support/contact">
              Review contact support
            </Link>
          </Stack>
        </section>
      </Stack>
    </TrustPageShell>
  );
}
import Link from "next/link";
