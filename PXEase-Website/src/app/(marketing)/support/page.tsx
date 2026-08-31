import Link from "next/link";

import {
  createRouteMetadata,
  EvidenceFolio,
  SectionIndex,
  SupportRouteList,
  TrustPageShell,
  TrustSection,
} from "@/components/marketing/trust-support-legal";
import { WarningNotice } from "@/components/ui/Notice";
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

const SUPPORT_DESTINATIONS = supportIndexContent.routes.map((destination) => ({
  route: getRoute(destination.routeId),
  title: destination.title,
  description: destination.body,
  ctaLabel: destination.ctaLabel,
}));
const SUPPORT_CLAIM_IDS = new Set([
  ...supportIndexContent.claimIds,
  ...supportFaq.flatMap(({ claimIds }) => claimIds),
]);

export default function SupportPage() {
  const now = new Date();
  const verified = selectVerifiedClaimsForRoute("support", now).filter(({ id }) =>
    SUPPORT_CLAIM_IDS.has(id),
  );
  const limitations = selectClaimDisclosuresForRoute("support", now).filter(({ id }) =>
    SUPPORT_CLAIM_IDS.has(id),
  );

  return (
    <TrustPageShell
      eyebrow={supportIndexContent.eyebrow}
      intro={supportIndexContent.summary}
      statusDetail="No support response time is approved"
      statusLabel="Self-service first"
      statusState="info"
      title={supportIndexContent.headline}
    >
      <div className={styles.routeBody}>
        <SectionIndex items={CONTENTS} />

        <TrustSection
          id="choose-a-path"
          kicker="Route by responsibility"
          purpose="answer"
          title="Choose the narrowest path"
          tone="page"
        >
          <SupportRouteList destinations={SUPPORT_DESTINATIONS} />
        </TrustSection>

        <TrustSection
          id="self-service"
          kicker="Safe recovery"
          purpose="operation"
          title="Keep sensitive actions in the account"
          tone="page"
        >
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
          <EvidenceFolio
            availability="available"
            claims={verified}
            summary={`Review ${String(verified.length)} current claim record`}
          />
        </TrustSection>

        <TrustSection
          id="current-state"
          kicker="Evidence state"
          purpose="decision"
          title="Prelaunch means prelaunch"
          tone="atmosphere"
        >
          <WarningNotice title={`Current release state: ${currentReleaseState.state}`}>
            <span>{supportIndexContent.releaseNotice}</span>
          </WarningNotice>
          <EvidenceFolio
            availability="unavailable"
            claims={limitations}
            summary={`Review ${String(limitations.length)} unqualified claim records`}
          />
        </TrustSection>

        <TrustSection
          id="questions"
          kicker="Current answers"
          purpose="answer"
          title="Common questions"
          tone="atmosphere"
        >
          <dl className={styles.faqTranscript}>
            {supportFaq.map((item) => {
              const answerRoute = getRoute(item.routeId);
              return (
                <div className={styles.faqEntry} key={item.id}>
                  <dt>
                    <h3 className={styles.subheading}>{item.question}</h3>
                  </dt>
                  <dd>
                    <p>{item.answer}</p>
                    <Link className={styles.textLink} href={answerRoute.path}>
                      Open {answerRoute.label.toLocaleLowerCase("en-GB")}
                    </Link>
                  </dd>
                </div>
              );
            })}
          </dl>
        </TrustSection>

        <TrustSection
          id="contact"
          kicker="Bounded contact"
          purpose="operation"
          title="Contact only when self-service does not fit"
          tone="atmosphere"
        >
          <p className={styles.lede}>
            The contact page explains what can be collected and stays closed until privacy and
            delivery prerequisites are approved. It does not expose whether an account,
            organisation, purchase, licence, or case exists.
          </p>
          <Link className={styles.textLink} href="/support/contact">
            Review contact support
          </Link>
        </TrustSection>
      </div>
    </TrustPageShell>
  );
}
