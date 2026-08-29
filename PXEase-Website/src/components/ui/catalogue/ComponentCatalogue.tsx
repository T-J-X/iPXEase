import type { CSSProperties, ReactNode } from "react";

import {
  DangerButton,
  PrimaryButton,
  QuietButton,
  SecondaryButton,
} from "../Button";
import { Checkbox } from "../Checkbox";
import { CheckoutAction } from "../CheckoutAction";
import { Cluster } from "../Cluster";
import { CodeField } from "../CodeField";
import { Container } from "../Container";
import { Divider } from "../Divider";
import { ErrorSummary } from "../ErrorSummary";
import { EvidenceList } from "../EvidenceList";
import { InlineError, TextField } from "../Field";
import { Grid } from "../Grid";
import { IconButton } from "../IconButton";
import {
  LinkButton,
  PrimaryLinkButton,
  QuietLinkButton,
  SecondaryLinkButton,
} from "../LinkButton";
import {
  DangerNotice,
  InfoNotice,
  SuccessNotice,
  WarningNotice,
} from "../Notice";
import { PasswordField } from "../PasswordField";
import { PlanComparison } from "../PlanComparison";
import { PlanSummary } from "../PlanSummary";
import { PricePreview } from "../PricePreview";
import { DeterminateProgress, IndeterminateProgress } from "../ProgressState";
import { RadioGroup } from "../RadioGroup";
import {
  ResponsiveRecords,
  type ResponsiveRecordColumns,
} from "../ResponsiveRecords";
import { Section } from "../Section";
import { Select } from "../Select";
import { SkeletonBlock, SkeletonCircle, SkeletonText } from "../Skeleton";
import { Stack } from "../Stack";
import { StatusLabel } from "../StatusLabel";
import { Tooltip } from "../Tooltip";
import { DesktopBreak } from "../TypeBreak";
import { ControlBoundaryMatrix } from "../marketing/ControlBoundaryMatrix";
import { CopyLeadingEvidenceChapter } from "../marketing/EvidenceChapter";
import {
  OperationalLedger,
  OperationalLedgerStep,
} from "../marketing/OperationalLedger";
import { ReleaseCTA } from "../marketing/ReleaseCTA";
import { RequirementsTranscript } from "../marketing/RequirementsTranscript";
import { ShortAnswerSlab } from "../marketing/ShortAnswerSlab";
import { SignalAperture } from "../marketing/SignalAperture";
import { CatalogueInteractions } from "./CatalogueInteractions";
import styles from "./catalogue.module.css";

type CatalogueSectionProps = {
  children: ReactNode;
  description: ReactNode;
  id: string;
  index: string;
  title: ReactNode;
};

function CatalogueSection({
  children,
  description,
  id,
  index,
  title,
}: CatalogueSectionProps) {
  const titleId = `${id}-title`;

  return (
    <section aria-labelledby={titleId} className={styles.section} id={id}>
      <Container>
        <Stack gap="section">
          <header className={styles.sectionHeader}>
            <p className={styles.sectionIndex}>{index}</p>
            <div className={styles.sectionHeading}>
              <h2 className={styles.sectionTitle} id={titleId}>
                {title}
              </h2>
              <p className={styles.sectionDescription}>{description}</p>
            </div>
          </header>
          <div className={styles.samples}>{children}</div>
        </Stack>
      </Container>
    </section>
  );
}

type SampleProps = {
  children: ReactNode;
  description?: ReactNode;
  label: string;
  title: ReactNode;
};

function Sample({ children, description, label, title }: SampleProps) {
  return (
    <div className={styles.sample}>
      <header className={styles.sampleHeader}>
        <h3 className={styles.sampleTitle}>{title}</h3>
        <p className={styles.sampleLabel}>{label}</p>
      </header>
      {description ? <p className={styles.sampleCopy}>{description}</p> : null}
      {children}
    </div>
  );
}

type SwatchStyle = CSSProperties & {
  "--ipx-swatch": string;
  "--ipx-swatch-text"?: string;
};

function Swatch({
  label,
  text,
  token,
}: {
  label: string;
  text?: string;
  token: string;
}) {
  const style: SwatchStyle = {
    "--ipx-swatch": `var(${token})`,
    "--ipx-swatch-text": text ? `var(${text})` : "var(--ipx-color-text)",
  };

  return (
    <div className={styles.swatch} style={style}>
      <strong>{label}</strong>
      <code>{token}</code>
    </div>
  );
}

type CatalogueRecord = {
  evidence: ReactNode;
  id: string;
  scope: string;
  status: ReactNode;
};

const recordColumns: ResponsiveRecordColumns<CatalogueRecord> = [
  {
    cell: (row) => row.scope,
    header: "Scope",
    id: "scope",
  },
  {
    cell: (row) => row.status,
    header: "Status",
    id: "status",
  },
  {
    cell: (row) => row.evidence,
    header: "Evidence",
    id: "evidence",
  },
];

const records: readonly CatalogueRecord[] = [
  {
    evidence: "SHA-256 · 6f9c…8d31",
    id: "catalogue-macos",
    scope: "macOS 15.4 · arm64",
    status: <StatusLabel label="Qualified" state="success" />,
  },
  {
    evidence:
      "Replay required after the next release-candidate identity changes.",
    id: "catalogue-uefi",
    scope:
      "UEFI virtual machine with an intentionally long technical platform label",
    status: <StatusLabel label="Open" state="warning" />,
  },
];

export function ComponentCatalogue() {
  return (
    <main className={styles.catalogue} data-component-catalogue>
      <header className={styles.masthead}>
        <Container>
          <Stack gap="content">
            <p className={styles.eyebrow}>
              IPXEase · first-party interface substrate
            </p>
            <h1 className={styles.mastheadTitle}>
              Boot signal, without borrowed chrome.
            </h1>
            <p className={styles.mastheadDeck}>
              A non-production catalogue for semantic tokens, resilient type,
              accessible controls, responsive records, and protected-value
              shells. Every claim and identifier on this route is synthetic.
            </p>
            <dl className={styles.metadata}>
              <div className={styles.metadataItem}>
                <dt>Review widths</dt>
                <dd>320 · 768 · 1440 CSS px</dd>
              </div>
              <div className={styles.metadataItem}>
                <dt>Colour modes</dt>
                <dd>dark · light · contrast · forced</dd>
              </div>
              <div className={styles.metadataItem}>
                <dt>Motion</dt>
                <dd>full · reduced · static fallback</dd>
              </div>
              <div className={styles.metadataItem}>
                <dt>Text stress</dt>
                <dd>long IDs · punctuation · +30% expansion</dd>
              </div>
            </dl>
          </Stack>
        </Container>
      </header>

      <CatalogueSection
        description="Raw pigment remains private to the token layer. Product code consumes semantic roles that can change coherently across light, dark, contrast, transparency, motion, and forced-colour modes."
        id="tokens"
        index="01 / 09"
        title="Semantic colour and mode boundaries"
      >
        <Sample label="semantic.css" title="Core semantic roles">
          <div className={styles.swatches}>
            <Swatch label="Page" token="--ipx-color-page" />
            <Swatch label="Surface" token="--ipx-color-surface" />
            <Swatch
              label="Signal"
              text="--ipx-color-on-signal"
              token="--ipx-color-signal"
            />
            <Swatch
              label="Selection"
              text="--ipx-color-on-selection"
              token="--ipx-color-selection"
            />
            <Swatch
              label="Success"
              text="--ipx-color-page"
              token="--ipx-color-success"
            />
            <Swatch
              label="Warning"
              text="--ipx-color-page"
              token="--ipx-color-warning"
            />
            <Swatch
              label="Danger"
              text="--ipx-color-page"
              token="--ipx-color-danger"
            />
          </div>
        </Sample>

        <Sample
          description="The same markup inherits each deterministic test mode. User preference media queries remain active outside the catalogue."
          label="data-theme · data-contrast · data-motion"
          title="Deterministic mode fixtures"
        >
          <div className={styles.modeGrid}>
            <div className={styles.modePanel} data-theme="dark">
              <p className={styles.modeLabel}>Dark</p>
              <StatusLabel label="Signal acquired" state="signal" />
              <p className={styles.sampleCopy}>
                Graphite page, restrained cyan edge.
              </p>
            </div>
            <div className={styles.modePanel} data-theme="light">
              <p className={styles.modeLabel}>Light</p>
              <StatusLabel label="Evidence current" state="success" />
              <p className={styles.sampleCopy}>Warm paper, technical ink.</p>
            </div>
            <div
              className={styles.modePanel}
              data-contrast="more"
              data-theme="dark"
            >
              <p className={styles.modeLabel}>Increased contrast</p>
              <StatusLabel label="Boundary visible" state="warning" />
              <p className={styles.sampleCopy}>
                Muted copy rises to text colour.
              </p>
            </div>
            <div className={styles.modePanel} data-motion="reduced">
              <p className={styles.modeLabel}>Reduced motion</p>
              <SkeletonText />
              <p className={styles.sampleCopy}>
                Animation settles to one instant frame.
              </p>
            </div>
            <div className={styles.modePanel} data-transparency="reduced">
              <p className={styles.modeLabel}>Reduced transparency</p>
              <p className={styles.sampleCopy}>
                Translucent surfaces become opaque.
              </p>
            </div>
            <div className={styles.modePanel} data-font="fallback">
              <p className={styles.modeLabel}>Font failure</p>
              <p className={styles.sampleCopy}>
                Fallback metrics preserve the rag.
              </p>
            </div>
          </div>
        </Sample>
      </CatalogueSection>

      <CatalogueSection
        description="Bounded fluid roles own size, leading, optical weight, tracking, and measure. Explicit break hooks are content decisions, not a licence for page-local type values."
        id="typography"
        index="02 / 09"
        title="Editorial type under technical pressure"
      >
        <Sample
          label="ipx-type-*"
          title="Role specimens and compact line breaking"
        >
          <div className={styles.typeSpecimen}>
            <p className="ipx-type-display">
              Start clean.
              <DesktopBreak /> See every boundary.
            </p>
            <p className="ipx-type-title">
              A boot path you can inspect before it changes a machine.
            </p>
            <p className="ipx-type-heading">
              Evidence stays attached to the exact release identity.
            </p>
            <p className="ipx-type-deck">
              IPXEase prepares a network-boot path while keeping router
              authority, operator choices, and generated bytes distinct.
            </p>
            <p className="ipx-type-body">
              Punctuation stress: “quoted evidence”, parenthetical qualifiers,
              paths/with/slashes, en dashes, colons: semicolons; and a final
              question?
            </p>
            <p className="ipx-type-label">
              Evidence chapter · release candidate
            </p>
            <p className="ipx-type-telemetry">
              2026-08-29T14:03:27.184Z · eth0 · 192.0.2.42:4011
            </p>
            <p className={styles.technicalLine}>
              sha256:6f9c77b3af0a405de6aaec72198ca8bb6b8bb42ec40be432ee1f26e8139b8d31
            </p>
          </div>
        </Sample>

        <Sample
          description="This intentionally verbose sentence is roughly thirty percent longer than the source-shaped equivalent and must still reflow without clipping, collision, truncation, or horizontal scrolling."
          label="+30% expansion"
          title="Expanded copy fixture"
        >
          <p className={styles.expansionSample}>
            Confirm the complete device identity again before permanently
            removing this licence assignment from the organisation’s carefully
            retained operational record.
          </p>
        </Sample>
      </CatalogueSection>

      <CatalogueSection
        description="Container, Stack, Cluster, and Grid expose a small responsive vocabulary. These framed specimens supplement, but do not replace, real browser captures at the required widths."
        id="layout"
        index="03 / 09"
        title="Responsive geometry without page templates"
      >
        <Sample label="320 · 768 · wide" title="Viewport stress frames">
          <div className={styles.viewportGrid}>
            {(["compact", "tablet", "wide"] as const).map((width) => (
              <div className={styles.viewport} data-width={width} key={width}>
                <p className={styles.viewportLabel}>{width}</p>
                <Stack gap="control">
                  <div className={styles.layoutCell}>Stack · first signal</div>
                  <Cluster justify="between">
                    <div className={styles.layoutCell}>Cluster A</div>
                    <div className={styles.layoutCell}>Cluster B</div>
                  </Cluster>
                  <Grid layout="auto">
                    <div className={styles.layoutCell}>Grid 01</div>
                    <div className={styles.layoutCell}>Grid 02</div>
                  </Grid>
                </Stack>
              </div>
            ))}
          </div>
        </Sample>
      </CatalogueSection>

      <CatalogueSection
        description="Explicit exports replace boolean-prop combinations. Buttons retain their label width while pending, links preserve anchor semantics, and icon-only actions require a name."
        id="controls"
        index="04 / 09"
        title="Controls with complete non-hover states"
      >
        <Sample
          label="default · disabled · pending"
          title="Button and link variants"
        >
          <div className={styles.controlSurface}>
            <Stack gap="content">
              <Cluster>
                <PrimaryButton>Prepare boot path</PrimaryButton>
                <SecondaryButton>Inspect evidence</SecondaryButton>
                <QuietButton>Read method</QuietButton>
                <DangerButton>Remove assignment</DangerButton>
              </Cluster>
              <Cluster>
                <PrimaryButton disabled>Unavailable</PrimaryButton>
                <SecondaryButton isPending pendingLabel="Verifying…">
                  Verify release
                </SecondaryButton>
                <PrimaryLinkButton href="#feedback">
                  View states
                </PrimaryLinkButton>
                <SecondaryLinkButton href="#forms">
                  Review fields
                </SecondaryLinkButton>
                <QuietLinkButton href="#tokens">Token contract</QuietLinkButton>
                <LinkButton disabled href="#layout">
                  Disabled link
                </LinkButton>
              </Cluster>
              <Cluster>
                <Tooltip
                  content="Inspect the synthetic boot signal"
                  id="catalogue-inspect-tooltip"
                >
                  <IconButton label="Inspect boot signal">
                    <span aria-hidden="true">↗</span>
                  </IconButton>
                </Tooltip>
                <span className={styles.sampleCopy}>
                  Tooltip appears for pointer hover and keyboard focus.
                </span>
              </Cluster>
            </Stack>
          </div>
        </Sample>
      </CatalogueSection>

      <CatalogueSection
        description="Labels, names, autocomplete intent, hint and error associations, pending copy, and native choice controls remain explicit. The password reveal action is a sibling slot, never a duplicate-ID wrapper."
        id="forms"
        index="05 / 09"
        title="Account forms that tolerate autofill and failure"
      >
        <Sample
          label="valid · hint · error · disabled"
          title="Field compositions"
        >
          <div className={styles.formSurface}>
            <div className={styles.formColumns}>
              <Stack gap="content">
                <TextField
                  autoComplete="email"
                  hint="Use the address attached to the organisation."
                  id="catalogue-email"
                  label="Email address"
                  name="email"
                  placeholder="operator@example.com"
                  type="email"
                />
                <PasswordField
                  autoFocus={false}
                  hint="Reveal changes presentation only; the value remains in the input."
                  id="catalogue-password"
                  label="Current password"
                  name="password"
                  purpose="current"
                  required
                />
                <CodeField
                  error="Enter the six-digit code before it expires."
                  id="catalogue-code"
                  label="Authentication code"
                  maxLength={6}
                  name="code"
                  purpose="one-time-code"
                  required
                />
              </Stack>
              <Stack gap="content">
                <TextField
                  autoComplete="organization"
                  defaultValue="Synthetic operations group"
                  disabled
                  id="catalogue-organisation"
                  label="Locked organisation"
                  name="organisation"
                />
                <Select
                  autoComplete="country-name"
                  defaultValue="gb"
                  hint="Used only to format the synthetic billing preview."
                  id="catalogue-country"
                  label="Country or region"
                  name="country"
                  options={[
                    { label: "United Kingdom", value: "gb" },
                    { label: "Germany", value: "de" },
                    { label: "United States", value: "us" },
                  ]}
                />
                <Checkbox
                  hint="This fixture never contacts a service."
                  id="catalogue-consent"
                  label="Send a synthetic completion notice"
                  name="consent"
                  defaultChecked
                />
                <RadioGroup
                  defaultValue="manual"
                  hint="The operator remains the authority for the final action."
                  id="catalogue-mode"
                  legend="Completion mode"
                  name="mode"
                  options={[
                    {
                      description: "Pause with evidence ready for review.",
                      id: "manual",
                      label: "Manual review",
                      value: "manual",
                    },
                    {
                      description: "Unavailable in this catalogue fixture.",
                      disabled: true,
                      id: "automatic",
                      label: "Automatic continuation",
                      value: "automatic",
                    },
                  ]}
                  required
                />
              </Stack>
            </div>
          </div>
        </Sample>

        <Sample label="summary · inline" title="Validation recovery">
          <div className={styles.formSurface}>
            <Stack gap="content">
              <ErrorSummary
                errors={[
                  {
                    fieldId: "catalogue-email",
                    message: "Enter an email address in the expected format.",
                  },
                  {
                    fieldId: "catalogue-code",
                    message: "Enter the complete authentication code.",
                  },
                ]}
                headingLevel="h4"
              />
              <InlineError>
                The server rejected this synthetic value without echoing it.
              </InlineError>
            </Stack>
          </div>
        </Sample>
      </CatalogueSection>

      <CatalogueSection
        description="Notices separate tone from urgency, statuses carry text and shape, progress stays native, skeletons are hidden from accessibility APIs, and records retain table semantics while becoming labelled records below 768 px."
        id="feedback"
        index="06 / 09"
        title="Feedback, evidence, progress, and records"
      >
        <Sample
          label="info · success · warning · danger"
          title="Notice and status states"
        >
          <Grid layout="records">
            <InfoNotice title="Method note">
              No live service is called.
            </InfoNotice>
            <SuccessNotice title="Evidence attached">
              The synthetic checksum is bound to this fixture.
            </SuccessNotice>
            <WarningNotice title="Replay required">
              Re-run after the candidate identity changes.
            </WarningNotice>
            <DangerNotice title="Verification failed">
              The protected value remains unavailable.
            </DangerNotice>
          </Grid>
          <Cluster>
            <StatusLabel label="Neutral" state="neutral" />
            <StatusLabel label="Signal" state="signal" />
            <StatusLabel label="Qualified" state="success" />
            <StatusLabel label="Open" state="warning" />
            <StatusLabel label="Failed" state="danger" />
          </Cluster>
        </Sample>

        <Sample
          label="determinate · indeterminate · static"
          title="Progress and loading"
        >
          <Grid layout="records">
            <DeterminateProgress label="Evidence replay" value={68} />
            <IndeterminateProgress label="Checking candidate identity" />
            <output aria-busy="true" className={styles.skeletonRow}>
              <span className="ipx-sr-only">Loading synthetic record…</span>
              <SkeletonCircle />
              <span className={styles.skeletonLines}>
                <SkeletonText />
                <SkeletonText />
              </span>
            </output>
            <SkeletonBlock />
          </Grid>
        </Sample>

        <Sample
          label="table → labelled records"
          title="Responsive operational records"
        >
          <div className={styles.recordSurface}>
            <Stack gap="content">
              <ResponsiveRecords
                caption="Synthetic qualification records"
                columns={recordColumns}
                getRowKey={(row) => row.id}
                rows={records}
              />
              <ResponsiveRecords
                caption="Empty-state qualification records"
                columns={recordColumns}
                emptyState="No synthetic qualification records match this scope."
                getRowKey={(row) => row.id}
                rows={[]}
              />
            </Stack>
          </div>
        </Sample>

        <Sample label="evidence rail" title="Evidence list">
          <EvidenceList
            items={[
              {
                detail: "Bound to synthetic candidate catalogue-rc.4.",
                id: "hash",
                label: "Candidate hash",
                state: "success",
                status: "Recorded",
                value: "6f9c77b3…8d31",
              },
              {
                detail:
                  "A real release claim requires the frozen evidence packet.",
                id: "scope",
                label: "Qualification scope",
                state: "warning",
                status: "Fixture only",
                value: "macOS · virtual firmware · synthetic device",
              },
            ]}
          />
        </Sample>
      </CatalogueSection>

      <CatalogueSection
        description="Protected content is absent until state and policy permit it. Native dialog modality, safe initial focus, Escape handling, and trigger restoration stay inside presentation shells; business rules remain with the caller."
        id="sensitive"
        index="07 / 09"
        title="Sensitive presentation without business logic"
      >
        <div className={styles.sensitiveSurface}>
          <CatalogueInteractions />
        </div>
      </CatalogueSection>

      <CatalogueSection
        description="Seven named structures give page workers composition and hierarchy without collapsing the site into repeated cards. All content is visible without JavaScript or animation."
        id="marketing"
        index="08 / 09"
        title="Distinct marketing layout contracts"
      >
        <div className={styles.marketingFrame}>
          <SignalAperture
            actions={
              <Cluster>
                <PrimaryLinkButton href="#commerce">
                  Review plans
                </PrimaryLinkButton>
                <QuietLinkButton href="#feedback">
                  See evidence states
                </QuietLinkButton>
              </Cluster>
            }
            description="A synthetic aperture specimen with asymmetric copy, signal, and product-frame slots."
            eyebrow="Signal aperture · static fixture"
            headingLevel="h3"
            productFrame={
              <div className={styles.mediaPlaceholder}>Product frame slot</div>
            }
            releaseStatus={<StatusLabel label="Fixture" state="signal" />}
            signal={
              <div className={styles.mediaPlaceholder}>Boot signal slot</div>
            }
            title="Know what will answer before the first packet leaves."
          />
          <ShortAnswerSlab
            answer="No. IPXEase does not become the LAN’s general DHCP authority."
            detail="The product contract separates its boot response from router-owned address assignment."
            evidence={<StatusLabel label="Boundary stated" state="success" />}
            eyebrow="Short answer"
          />
          <OperationalLedger
            eyebrow="Operational ledger"
            headingLevel="h3"
            intro="Each step names its input, authority, evidence, blocked state, and next action."
            title="One run, with the control boundary visible"
          >
            <OperationalLedgerStep
              authority="Operator"
              blockedState="No target interface selected"
              evidence="Interface identifier and route scope"
              headingLevel="h4"
              input="A synthetic interface choice"
              nextAction="Review the generated plan"
              number="01"
              title="Select the serving boundary"
            />
          </OperationalLedger>
          <CopyLeadingEvidenceChapter
            body={
              <p>
                Copy and media occupy unequal rails so screenshot changes do not
                redefine the component geometry.
              </p>
            }
            eyebrow="Evidence chapter"
            headingLevel="h3"
            media={
              <div className={styles.mediaPlaceholder}>Evidence media slot</div>
            }
            title="Show what the product observed, then say what it means"
            topology={<StatusLabel label="Copy leading" state="neutral" />}
          />
          <ControlBoundaryMatrix
            boundaries={[
              {
                id: "address",
                operator: "Chooses the serving interface",
                product: "Prepares scoped boot responses",
                router: "Assigns the client address",
                subject: "Address authority",
              },
            ]}
            eyebrow="Control-boundary matrix"
            headingLevel="h3"
            intro="Responsibilities remain legible when the table becomes records."
            title="Who controls each network decision"
          />
          <RequirementsTranscript
            eyebrow="Requirements transcript"
            headingLevel="h3"
            intro="Status, value, and evidence remain separate fields."
            items={[
              {
                evidence: "Synthetic probe · 14:03:27Z",
                id: "port",
                label: "UDP 4011",
                state: "success",
                status: "Available",
                value: "No listener detected in this fixture",
              },
            ]}
            title="Preflight, written as evidence"
          />
          <ReleaseCTA
            description="The action pair and release status keep their own rail at wide widths and reflow naturally on compact screens."
            eyebrow="Release action"
            headingLevel="h3"
            primaryAction={
              <PrimaryLinkButton href="#tokens">
                Inspect tokens
              </PrimaryLinkButton>
            }
            secondaryAction={
              <QuietLinkButton href="#forms">Review fields</QuietLinkButton>
            }
            status={<StatusLabel label="Catalogue only" state="neutral" />}
            title="Carry the interface contract into a real route"
          />
        </div>
      </CatalogueSection>

      <CatalogueSection
        description="Commerce shells render loading, ready, unavailable, and error states without prices or vendor logic becoming design-system truth. Consumer workstreams supply validated content and actions."
        id="commerce"
        index="09 / 09"
        title="Price and checkout presentation seams"
      >
        <Sample
          label="loading · ready · unavailable · error"
          title="Price previews"
        >
          <Grid layout="records">
            <PricePreview label="Loading price" state="loading" />
            <PricePreview
              amount="£149"
              cadence="one-time"
              label="Synthetic preview"
              note="Fixture amount only. W03 remains the source of commercial truth."
              state="ready"
            />
            <PricePreview
              label="Unavailable preview"
              message="A validated price was not returned for this region."
              state="unavailable"
            />
            <PricePreview
              label="Failed preview"
              message="The synthetic price request failed without exposing vendor details."
              state="error"
            />
          </Grid>
        </Sample>

        <Sample
          label="summary · comparison · checkout"
          title="Plan composition"
        >
          <Stack gap="content">
            <PlanSummary
              description="Synthetic plan text for spacing and expansion review."
              name="Operator edition"
              price={{
                amount: "£149",
                cadence: "one-time",
                label: "Fixture price",
                note: "Not a commercial claim.",
                state: "ready",
              }}
              status={<StatusLabel label="Fixture" state="neutral" />}
            />
            <PlanComparison
              caption="Synthetic plan comparison"
              plans={[
                { id: "operator", label: "Operator" },
                { id: "team", label: "Team" },
              ]}
              rows={[
                {
                  detail: "Presentation fixture, not entitlement truth.",
                  id: "devices",
                  label: "Device records",
                  values: { operator: "1", team: "10" },
                },
                {
                  id: "evidence",
                  label: "Evidence export",
                  values: { operator: "Included", team: "Included" },
                },
              ]}
            />
            <Divider />
            <Grid layout="records">
              <CheckoutAction
                label="Preparing synthetic checkout…"
                state="pending"
              />
              <CheckoutAction
                action={
                  <PrimaryLinkButton href="#commerce">
                    Continue to fixture
                  </PrimaryLinkButton>
                }
                note="The caller owns vendor readiness and redirect policy."
                state="ready"
              />
              <CheckoutAction
                message="Checkout is not available in this non-production catalogue."
                state="unavailable"
              />
              <CheckoutAction
                message="The synthetic checkout preparation failed."
                state="error"
              />
            </Grid>
          </Stack>
        </Sample>
      </CatalogueSection>

      <Section surface="contrast">
        <Container>
          <p className={styles.technicalLine}>
            End of catalogue · test every mode in a real browser before
            integration evidence is marked passed.
          </p>
        </Container>
      </Section>
    </main>
  );
}
