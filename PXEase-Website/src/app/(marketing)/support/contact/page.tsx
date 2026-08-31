import Link from "next/link";

import {
  createRouteMetadata,
  EvidenceLedger,
  SectionIndex,
  SupportContactForm,
  TrustPageShell,
  TrustSection,
} from "@/components/marketing/trust-support-legal";
import { selectClaimDisclosuresForRoute } from "@/content/claims";
import { getApprovedLegalDocument, getLegalDocument } from "@/content/legal";
import { supportContactContent } from "@/content/support";
import { SUPPORT_TOPICS, type SupportTopic } from "@/features/support/public";

import styles from "@/components/marketing/trust-support-legal/trust-support-legal.module.css";

// cspell:ignore lede

export const metadata = createRouteMetadata("support-contact");

const CONTENTS = [
  { id: "scope", label: "Scope" },
  { id: "privacy", label: "Privacy gate" },
  { id: "contact-form", label: "Contact form" },
  { id: "service-boundary", label: "Service boundary" },
] as const;

function supportTopic(value: string | string[] | undefined): SupportTopic | undefined {
  if (typeof value !== "string") return undefined;
  return SUPPORT_TOPICS.find((topic) => topic === value);
}

export default async function SupportContactPage({
  searchParams,
}: {
  readonly searchParams: Promise<Readonly<Record<string, string | string[] | undefined>>>;
}) {
  const now = new Date();
  const privacy = getLegalDocument("privacy");
  const approvedPrivacy = getApprovedLegalDocument("privacy", now);
  const parameters = await searchParams;
  const defaultTopic = supportTopic(parameters.topic);
  const limitations = selectClaimDisclosuresForRoute("support-contact", now);
  const deliveryReady = !supportContactContent.deliveryStatus.startsWith("pending-");
  const contactEnabled = approvedPrivacy !== null && deliveryReady;

  return (
    <TrustPageShell
      eyebrow={supportContactContent.eyebrow}
      intro={supportContactContent.summary}
      statusDetail={
        contactEnabled
          ? "Consent, retention, and delivery gates are current"
          : supportContactContent.unavailableMessage
      }
      statusLabel={contactEnabled ? "Collection approved" : "Collection blocked"}
      statusState={contactEnabled ? "success" : "warning"}
      title={supportContactContent.headline}
    >
      <div className={styles.routeBody}>
        <SectionIndex items={CONTENTS} />

        <TrustSection
          id="scope"
          kicker="Bounded request"
          purpose="answer"
          title="What belongs here"
          tone="page"
        >
          <div className={styles.intakeProtocol}>
            <section aria-labelledby="safe-to-send">
              <h3 className={styles.subheading} id="safe-to-send">
                Safe to send
              </h3>
              <ul className={styles.plainList}>
                {supportContactContent.safeToInclude.map((item) => (
                  <li key={item}>{item}</li>
                ))}
              </ul>
            </section>
            <section aria-labelledby="never-send">
              <h3 className={styles.subheading} id="never-send">
                Never send
              </h3>
              <ul className={styles.plainList}>
                {supportContactContent.neverInclude.map((item) => (
                  <li key={item}>{item}</li>
                ))}
              </ul>
            </section>
          </div>
          <p className={styles.lede}>Attachments are not accepted at launch.</p>
        </TrustSection>

        <TrustSection
          id="privacy"
          kicker="Collection authority"
          purpose="decision"
          title="Privacy approval comes first"
          tone="page"
        >
          <div className={styles.publicationGate}>
            <p className={styles.publicationState}>Collection remains blocked</p>
            <p>
              Record {privacy.slug}, version {privacy.version}, is currently{" "}
              <strong>{privacy.status}</strong>. Its effective and review dates are not approved.
            </p>
            <p>{privacy.approvalRequirement}</p>
            <p>
              Until that named qualified review exists, the production action does not persist a
              message or enqueue an email.
            </p>
            <p>
              Delivery state: {supportContactContent.deliveryStatus}.{" "}
              {supportContactContent.unavailableMessage}
            </p>
            <Link className={styles.textLink} href="/legal/privacy">
              Review the privacy publication state
            </Link>
          </div>
        </TrustSection>

        <TrustSection
          id="contact-form"
          kicker="Support action"
          purpose="operation"
          title="Contact form"
          tone="atmosphere"
        >
          <SupportContactForm
            {...(defaultTopic ? { defaultTopic } : {})}
            enabled={contactEnabled}
          />
        </TrustSection>

        <TrustSection
          id="service-boundary"
          kicker="No hidden promise"
          purpose="evidence"
          title="Service boundary"
          tone="atmosphere"
        >
          <p className={styles.lede}>{supportContactContent.responseNotice}</p>
          <p className={styles.lede}>
            A generic acknowledgement confirms only that the bounded action accepted a request. It
            does not confirm account existence, entitlement, priority, resolution, or product
            compatibility.
          </p>
          <EvidenceLedger availability="unavailable" claims={limitations} />
        </TrustSection>
      </div>
    </TrustPageShell>
  );
}
