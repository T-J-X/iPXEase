import {
  Body,
  Button,
  Container,
  Head,
  Heading,
  Hr,
  Html,
  Link,
  Preview,
  Section,
  Text,
} from "react-email";
import * as React from "react";

import type { EmailAction, EmailCopy } from "../../src/features/email/model/delivery";
import { emailColours, emailTypography } from "../theme";

export interface IPXEaseEmailProps {
  readonly copy: EmailCopy;
}

export function IPXEaseEmail({ copy }: IPXEaseEmailProps) {
  const preferencesAction = preferenceAction(copy);

  return (
    <Html lang="en" dir="ltr">
      <Head>
        <meta name="color-scheme" content="dark light" />
        <meta name="supported-color-schemes" content="dark light" />
        <style>{darkModeStyles}</style>
      </Head>
      <Preview>{copy.preheader}</Preview>
      <Body className="IPXEase-email-body" style={styles.body}>
        <Container className="IPXEase-email-container" style={styles.container}>
          <main style={styles.main}>
            <Section style={styles.header}>
              <Text style={styles.wordmark}>IPXEase</Text>
              <Text style={styles.signal}>ACCOUNT SIGNAL</Text>
            </Section>

            <Section style={styles.content}>
              <Heading as="h1" style={styles.heading}>
                {copy.heading}
              </Heading>
              <Text style={styles.greeting}>{copy.greeting}</Text>
              {copy.paragraphs.map((paragraph) => (
                <Text key={paragraph} style={styles.paragraph}>
                  {paragraph}
                </Text>
              ))}

              {copy.details !== undefined && copy.details.length > 0 ? (
                <section aria-label="Message details" style={styles.semanticSection}>
                  <Section style={styles.details}>
                    {copy.details.map((detail) => (
                      <Text key={detail.label} style={styles.detail}>
                        <strong>{detail.label}:</strong> {detail.value}
                      </Text>
                    ))}
                  </Section>
                </section>
              ) : null}

              {copy.primaryAction === undefined ? null : (
                <Section style={styles.actionSection}>
                  <Button
                    href={copy.primaryAction.url}
                    target="_blank"
                    rel="noopener noreferrer"
                    style={styles.primaryAction}
                  >
                    {copy.primaryAction.label}
                  </Button>
                </Section>
              )}

              {copy.secondaryAction === undefined ? null : (
                <Text style={styles.secondaryAction}>
                  <Link
                    href={copy.secondaryAction.url}
                    target="_blank"
                    rel="noopener noreferrer"
                    style={styles.link}
                  >
                    {copy.secondaryAction.label}
                  </Link>
                </Text>
              )}
            </Section>

            <Hr style={styles.rule} />

            <Section style={styles.footer}>
              {copy.category === "marketing" && preferencesAction !== undefined ? (
                <Text style={styles.footerText}>
                  This is optional IPXEase product email.{" "}
                  <Link href={preferencesAction.url} style={styles.footerLink}>
                    Manage your email preferences
                  </Link>
                  .
                </Text>
              ) : (
                <Text style={styles.footerText}>
                  IPXEase sent this essential service message about your account or request. It is
                  not marketing.
                </Text>
              )}
              <Text style={styles.footerText}>
                Do not reply with passwords, recovery codes, licence keys or payment information.
              </Text>
            </Section>
          </main>
        </Container>
      </Body>
    </Html>
  );
}

function preferenceAction(copy: EmailCopy): EmailAction | undefined {
  return [copy.primaryAction, copy.secondaryAction].find(
    (candidate) => candidate?.label === "Manage email preferences",
  );
}

const styles = {
  body: {
    backgroundColor: emailColours.ink950,
    color: emailColours.frost50,
    fontFamily: emailTypography.body,
    margin: "0",
    padding: "24px 12px",
  },
  container: {
    backgroundColor: emailColours.ink900,
    border: `1px solid ${emailColours.graphite750}`,
    borderRadius: "12px",
    margin: "0 auto",
    maxWidth: "600px",
    overflow: "hidden",
  },
  main: {
    display: "block",
  },
  header: {
    backgroundColor: emailColours.graphite850,
    borderBottom: `1px solid ${emailColours.graphite750}`,
    padding: "24px 32px 20px",
  },
  wordmark: {
    color: emailColours.frost50,
    fontFamily: emailTypography.mono,
    fontSize: "18px",
    fontWeight: "700",
    letterSpacing: "0.14em",
    lineHeight: "24px",
    margin: "0",
  },
  signal: {
    color: emailColours.signalCyan,
    fontFamily: emailTypography.mono,
    fontSize: "11px",
    fontWeight: "700",
    letterSpacing: "0.12em",
    lineHeight: "16px",
    margin: "6px 0 0",
  },
  content: {
    padding: "32px",
  },
  heading: {
    color: emailColours.paper50,
    fontSize: "28px",
    fontWeight: "700",
    letterSpacing: "-0.02em",
    lineHeight: "36px",
    margin: "0 0 24px",
  },
  greeting: {
    color: emailColours.frost50,
    fontSize: "16px",
    lineHeight: "26px",
    margin: "0 0 16px",
  },
  paragraph: {
    color: emailColours.frost50,
    fontSize: "16px",
    lineHeight: "26px",
    margin: "0 0 16px",
  },
  details: {
    backgroundColor: emailColours.graphite850,
    border: `1px solid ${emailColours.graphite750}`,
    borderRadius: "8px",
    margin: "24px 0",
    padding: "16px 18px 8px",
  },
  semanticSection: {
    display: "block",
    margin: "0",
    padding: "0",
  },
  detail: {
    color: emailColours.frost50,
    fontSize: "14px",
    lineHeight: "22px",
    margin: "0 0 8px",
  },
  actionSection: {
    margin: "28px 0 16px",
  },
  primaryAction: {
    backgroundColor: emailColours.signalCyan,
    borderRadius: "7px",
    color: emailColours.ink950,
    display: "inline-block",
    fontSize: "16px",
    fontWeight: "700",
    lineHeight: "20px",
    padding: "14px 20px",
    textDecoration: "none",
  },
  secondaryAction: {
    fontSize: "15px",
    lineHeight: "24px",
    margin: "12px 0 0",
  },
  link: {
    color: emailColours.signalCyan,
    textDecoration: "underline",
  },
  rule: {
    borderColor: emailColours.graphite750,
    borderStyle: "solid",
    borderWidth: "1px 0 0",
    margin: "0",
  },
  footer: {
    backgroundColor: emailColours.graphite850,
    padding: "20px 32px 24px",
  },
  footerText: {
    color: emailColours.steel300,
    fontSize: "12px",
    lineHeight: "19px",
    margin: "0 0 8px",
  },
  footerLink: {
    color: emailColours.signalCyan,
    textDecoration: "underline",
  },
} as const;

const darkModeStyles = `
  :root { color-scheme: dark light; supported-color-schemes: dark light; }
  @media (prefers-color-scheme: light) {
    .IPXEase-email-body { background-color: #F7F6F2 !important; }
    .IPXEase-email-container { box-shadow: 0 8px 24px rgba(7, 9, 12, 0.16) !important; }
  }
  a:focus { outline: 3px solid #F7F6F2 !important; outline-offset: 3px !important; }
`;
