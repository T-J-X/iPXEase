import {
  createRouteMetadata,
  EvidenceLedger,
  SectionIndex,
  SupportContactForm,
  TrustPageShell,
} from "@/components/marketing/trust-support-legal";
import { Stack } from "@/components/ui/Stack";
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
      <Stack gap="section">
        <SectionIndex items={CONTENTS} />

        <section className={styles.section} id="scope">
          <Stack gap="content">
            <p className={styles.kicker}>Bounded request</p>
            <h2 className={styles.sectionHeading}>What belongs here</h2>
            <div className={styles.cardGrid}>
              <div className={styles.card}>
                <h3 className={styles.subheading}>Safe to include</h3>
                <ul className={styles.plainList}>
                  {supportContactContent.safeToInclude.map((item) => (
                    <li key={item}>{item}</li>
                  ))}
                </ul>
              </div>
              <div className={styles.card}>
                <h3 className={styles.subheading}>Never include</h3>
                <ul className={styles.plainList}>
                  {supportContactContent.neverInclude.map((item) => (
                    <li key={item}>{item}</li>
                  ))}
                </ul>
              </div>
            </div>
            <p className={styles.lede}>Attachments are not accepted at launch.</p>
          </Stack>
        </section>

        <section className={styles.section} id="privacy">
          <Stack gap="content">
            <p className={styles.kicker}>Collection authority</p>
            <h2 className={styles.sectionHeading}>Privacy approval comes first</h2>
            <div className={styles.boundary}>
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
              <Link className={styles.inlineLink} href="/legal/privacy">
                Review the privacy publication state
              </Link>
            </div>
          </Stack>
        </section>

        <section className={styles.section} id="contact-form">
          <Stack gap="content">
            <p className={styles.kicker}>Support action</p>
            <h2 className={styles.sectionHeading}>Contact form</h2>
            <SupportContactForm
              {...(defaultTopic ? { defaultTopic } : {})}
              enabled={contactEnabled}
            />
          </Stack>
        </section>

        <section className={styles.section} id="service-boundary">
          <Stack gap="content">
            <p className={styles.kicker}>No hidden promise</p>
            <h2 className={styles.sectionHeading}>Service boundary</h2>
            <p className={styles.lede}>{supportContactContent.responseNotice}</p>
            <p className={styles.lede}>
              A generic acknowledgement confirms only that the bounded action accepted a request. It
              does not confirm account existence, entitlement, priority, resolution, or product
              compatibility.
            </p>
            <EvidenceLedger availability="unavailable" claims={limitations} />
          </Stack>
        </section>
      </Stack>
    </TrustPageShell>
  );
}
import Link from "next/link";
