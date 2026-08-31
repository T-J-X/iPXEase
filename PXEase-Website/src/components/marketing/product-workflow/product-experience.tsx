import Link from "next/link";

import { AuthorityToClientMap } from "@/components/brand/AuthorityToClientMap";

import type { EvidenceReference, ProductExperienceModel } from "./content-seams";
import { EvidenceReferences } from "./evidence-references";
import { ReleaseAction } from "./experience-elements";
import { ExperienceStatus } from "./experience-status";
import styles from "./product-workflow.module.css";

type ProductExperienceProps = Readonly<{
  content: ProductExperienceModel;
}>;

type Feature = ProductExperienceModel["features"]["items"][number];
type Boundary = ProductExperienceModel["boundaries"]["product"];

function mergeEvidence(
  ...groups: ReadonlyArray<readonly EvidenceReference[]>
): readonly EvidenceReference[] {
  const references = new Map<string, EvidenceReference>();

  for (const group of groups) {
    for (const reference of group) {
      const identity = `${reference.label}:${reference.reviewedAt}:${reference.href ?? "local"}`;
      if (!references.has(identity)) references.set(identity, reference);
    }
  }

  return [...references.values()];
}

function requireFeature(content: ProductExperienceModel, featureId: string): Feature {
  const feature = content.features.items.find((item) => item.id === featureId);
  if (!feature) throw new Error(`W09 product requires W03 feature ${featureId}`);
  return feature;
}

function FeatureBoundary({ feature }: { feature: Feature }) {
  return feature.boundary ? (
    <aside className={styles.featureBoundary}>
      <strong>Boundary</strong>
      <p>{feature.boundary}</p>
    </aside>
  ) : null;
}

function BoundaryColumn({ boundary }: { boundary: Boundary }) {
  return (
    <section className={styles.boundaryColumn}>
      <h3>{boundary.label}</h3>
      <ul>
        {boundary.facts.map((fact) => (
          <li key={fact.text}>
            <p>{fact.text}</p>
          </li>
        ))}
      </ul>
    </section>
  );
}

function ProductDossier({ content }: ProductExperienceProps) {
  const requirementEvidence = mergeEvidence(
    ...content.requirements.items.map((item) => item.evidence),
  );
  const limitationEvidence = mergeEvidence(...content.limitations.map((item) => item.evidence));
  const capabilityEvidence = mergeEvidence(
    ...content.capabilityIndex.items.map((item) => item.evidence),
  );
  const situationEvidence = mergeEvidence(...content.situations.map((item) => item.evidence));
  const questionEvidence = mergeEvidence(...content.questions.map((item) => item.evidence));

  return (
    <section className={styles.dossierScene} aria-labelledby="product-dossier-title">
      <div className={styles.shell}>
        <header className={styles.dossierLead}>
          <p className={styles.eyebrow}>{content.requirements.heading.eyebrow}</p>
          <h2 id="product-dossier-title">{content.requirements.heading.title}</h2>
          <p>{content.requirements.heading.introduction}</p>
        </header>

        <details className={styles.dossierDisclosure}>
          <summary>Open exact qualifications, limitations & questions</summary>
          <div className={styles.dossierContents}>
            <section aria-labelledby={content.requirements.heading.id}>
              <h3 id={content.requirements.heading.id}>Requirements & supported state</h3>
              <dl className={styles.requirementsList}>
                {content.requirements.items.map((item) => (
                  <div key={`${item.label}:${item.detail}`}>
                    <dt>
                      <ExperienceStatus label={item.value} tone={item.tone} />
                      <span>{item.label}</span>
                    </dt>
                    <dd>{item.detail}</dd>
                  </div>
                ))}
              </dl>
              <div className={styles.sectionEvidence}>
                <EvidenceReferences references={requirementEvidence} density="compact" />
              </div>
            </section>

            <section aria-label="Limitations and recovery">
              <h3>Limitations & recovery</h3>
              <ol className={styles.limitationList}>
                {content.limitations.map((item, index) => (
                  <li key={item.id} id={item.id}>
                    <span className={styles.indexNumber}>{String(index + 1).padStart(2, "0")}</span>
                    <div>
                      <header>
                        <h4>{item.title}</h4>
                        <ExperienceStatus label={item.status} tone={item.tone} />
                      </header>
                      <p>{item.detail}</p>
                      <Link href={item.nextAction.href}>{item.nextAction.label}</Link>
                    </div>
                  </li>
                ))}
              </ol>
              <div className={styles.sectionEvidence}>
                <EvidenceReferences references={limitationEvidence} density="compact" />
              </div>
            </section>

            <details id={content.capabilityIndex.heading.id} className={styles.nestedDisclosure}>
              <summary>Verified capability register</summary>
              <ol className={styles.capabilityRegister}>
                {content.capabilityIndex.items.map((capability) => (
                  <li key={capability.id} id={capability.id}>
                    <span className={styles.indexNumber}>
                      {String(capability.order).padStart(2, "0")}
                    </span>
                    <div>
                      <h4>{capability.title}</h4>
                      <p>{capability.detail}</p>
                    </div>
                  </li>
                ))}
              </ol>
              <div className={styles.sectionEvidence}>
                <EvidenceReferences references={capabilityEvidence} density="compact" />
              </div>
            </details>

            <details className={styles.nestedDisclosure}>
              <summary>Situations this control plane addresses</summary>
              <ol className={styles.situationRegister}>
                {content.situations.map((situation) => (
                  <li key={situation.id} id={situation.id}>
                    <span className={styles.indexNumber}>{situation.index}</span>
                    <div>
                      <h4>{situation.title}</h4>
                      <p>{situation.situation}</p>
                      <p>{situation.productResponse}</p>
                    </div>
                  </li>
                ))}
              </ol>
              <div className={styles.sectionEvidence}>
                <EvidenceReferences references={situationEvidence} density="compact" />
              </div>
            </details>

            <section aria-label="Product questions">
              <h3>Questions</h3>
              <div className={styles.questionList}>
                {content.questions.map((item) => (
                  <details key={item.id} id={item.id}>
                    <summary>{item.question}</summary>
                    <div>
                      <p>{item.answer}</p>
                      {item.nextAction ? (
                        <Link href={item.nextAction.href}>{item.nextAction.label}</Link>
                      ) : null}
                    </div>
                  </details>
                ))}
              </div>
              <div className={styles.sectionEvidence}>
                <EvidenceReferences references={questionEvidence} density="compact" />
              </div>
            </section>
          </div>
        </details>
      </div>
    </section>
  );
}

export function ProductExperience({ content }: ProductExperienceProps) {
  const nativeControlPlane = requireFeature(content, "feature-swift-native-control-plane");
  const bootProfiles = requireFeature(content, "feature-boot-profiles");
  const recipePacks = requireFeature(content, "feature-signed-recipe-packs");
  const sealedGeneration = requireFeature(content, "feature-sealed-menu-generation");
  const preparedReuse = requireFeature(content, "feature-reuse-prepared-material");
  const windowsModes = requireFeature(content, "feature-attended-unattended-windows");
  const protectedSmb = requireFeature(content, "feature-protected-smb-delivery");
  const setupOverrides = requireFeature(content, "feature-windows-requirement-overrides");
  const localAdministrator = requireFeature(content, "feature-local-administrator");
  const driverSources = requireFeature(content, "feature-windows-driver-sources");
  const secureBoot = content.limitations.find((item) => item.id === "limitation-secure-boot");
  const shortAnswer = content.shortAnswer.items[0];

  if (!secureBoot || !shortAnswer) {
    throw new Error("W09 product requires the W03 short answer and Secure Boot boundary");
  }

  const heroEvidence = mergeEvidence(
    content.hero.evidence,
    content.hero.media.evidence,
    nativeControlPlane.evidence,
    ...content.evidenceRibbon.map((item) => item.evidence),
  );
  const boundaryEvidence = mergeEvidence(
    ...[content.boundaries.product, content.boundaries.router, content.boundaries.operator].flatMap(
      (boundary) => boundary.facts.map((fact) => fact.evidence),
    ),
  );
  const preparationEvidence = mergeEvidence(
    bootProfiles.evidence,
    recipePacks.evidence,
    sealedGeneration.evidence,
    preparedReuse.evidence,
  );
  const windowsEvidence = mergeEvidence(
    windowsModes.evidence,
    setupOverrides.evidence,
    localAdministrator.evidence,
    secureBoot.evidence,
  );
  const deliveryEvidence = mergeEvidence(driverSources.evidence, protectedSmb.evidence);

  return (
    <main id="main-content" className={styles.experience} data-route={content.route} tabIndex={-1}>
      <section className={styles.productHero} aria-labelledby={content.hero.id}>
        <div className={styles.heroShell}>
          <header className={styles.heroCopy}>
            <p className={styles.eyebrow}>{content.hero.eyebrow}</p>
            <h1 id={content.hero.id}>{content.hero.title}</h1>
            <p className={styles.heroDeck}>{nativeControlPlane.body}</p>
          </header>

          <div className={styles.authorityComposition}>
            <header className={styles.authorityIntro}>
              <p className={styles.eyebrow}>{content.hero.media.title}</p>
              <h2 id="product-authority-map-title">{content.shortAnswer.title}</h2>
              <p id="product-authority-map-description">{content.hero.media.alt}</p>
            </header>
            <AuthorityToClientMap
              describedBy="product-authority-map-description"
              hostContext="laptop"
              labelledBy="product-authority-map-title"
              selectedRoute="windows"
            />
            <div className={styles.authorityCaption}>
              <p>{content.hero.media.caption}</p>
              <EvidenceReferences references={heroEvidence} density="compact" />
            </div>
            <FeatureBoundary feature={nativeControlPlane} />
          </div>
        </div>
      </section>

      <section className={styles.shortAnswerScene} aria-labelledby={content.shortAnswer.id}>
        <div className={styles.shell}>
          <header>
            <p className={styles.eyebrow}>{content.shortAnswer.eyebrow}</p>
            <h2 id={content.shortAnswer.id}>{content.shortAnswer.title}</h2>
          </header>
          <div>
            <p>{shortAnswer.text}</p>
            <EvidenceReferences references={shortAnswer.evidence} />
          </div>
        </div>
      </section>

      <section className={styles.boundaryBand} aria-labelledby={content.boundaries.heading.id}>
        <div className={styles.shell}>
          <header className={styles.sectionLead}>
            <p className={styles.eyebrow}>{content.boundaries.heading.eyebrow}</p>
            <h2 id={content.boundaries.heading.id}>{content.boundaries.heading.title}</h2>
            <p>{content.boundaries.heading.introduction}</p>
          </header>
          <div className={styles.boundaryColumns}>
            <BoundaryColumn boundary={content.boundaries.product} />
            <BoundaryColumn boundary={content.boundaries.router} />
            <BoundaryColumn boundary={content.boundaries.operator} />
          </div>
          <div className={styles.sectionEvidence}>
            <EvidenceReferences references={boundaryEvidence} density="compact" />
          </div>
        </div>
      </section>

      <section className={styles.capabilityScene} aria-labelledby="profile-recipe-title">
        <div className={styles.shell}>
          <header className={styles.sectionLead}>
            <p className={styles.eyebrow}>Prepared authority</p>
            <h2 id="profile-recipe-title">
              {bootProfiles.label} + {recipePacks.label}
            </h2>
          </header>
          <div className={styles.gridSevenFive}>
            <article className={styles.earnedCard} data-surface="profile-recipe">
              <div className={styles.objectHeading}>
                <span>Prepared source</span>
                <strong>Reviewed profile</strong>
              </div>
              <ol className={styles.publicationObject}>
                {[bootProfiles, recipePacks].map((feature, index) => (
                  <li key={feature.id}>
                    <span>{String(index + 1).padStart(2, "0")}</span>
                    <div>
                      <h3>{feature.label}</h3>
                      <p>{feature.body}</p>
                      <FeatureBoundary feature={feature} />
                    </div>
                  </li>
                ))}
              </ol>
            </article>
            <div className={styles.openFeatureStack}>
              {[sealedGeneration, preparedReuse].map((feature) => (
                <article key={feature.id} id={feature.id}>
                  <h3>{feature.label}</h3>
                  <p>{feature.body}</p>
                  <FeatureBoundary feature={feature} />
                </article>
              ))}
            </div>
          </div>
          <div className={styles.sectionEvidence}>
            <EvidenceReferences references={preparationEvidence} density="compact" />
          </div>
        </div>
      </section>

      <section className={styles.windowsScene} aria-labelledby="windows-path-title">
        <div className={styles.shell}>
          <div className={styles.gridFiveSeven}>
            <div className={styles.windowsCopy}>
              <p className={styles.eyebrow}>Named Windows route</p>
              <h2 id="windows-path-title">{windowsModes.label}</h2>
              <p>{windowsModes.body}</p>
              <FeatureBoundary feature={windowsModes} />
              <aside className={styles.secureBootBand}>
                <ExperienceStatus label={secureBoot.status} tone={secureBoot.tone} />
                <h3>{secureBoot.title}</h3>
                <p>{secureBoot.detail}</p>
              </aside>
            </div>

            <article className={styles.earnedCard} data-surface="windows-setup">
              <div className={styles.objectHeading}>
                <span>Windows Setup</span>
                <strong>{windowsModes.label}</strong>
              </div>
              <div className={styles.modePair} aria-label={windowsModes.label}>
                <span>Attended</span>
                <span>Unattended</span>
              </div>
              {[setupOverrides, localAdministrator].map((feature) => (
                <section key={feature.id} className={styles.windowsObjectRow}>
                  <h3>{feature.label}</h3>
                  <p>{feature.body}</p>
                  <FeatureBoundary feature={feature} />
                </section>
              ))}
            </article>
          </div>
          <div className={styles.sectionEvidence}>
            <EvidenceReferences references={windowsEvidence} density="compact" />
          </div>
        </div>
      </section>

      <section className={styles.deliveryScene} aria-labelledby="delivery-boundaries-title">
        <div className={styles.shell}>
          <header className={styles.sectionLead}>
            <p className={styles.eyebrow}>Delivery boundaries</p>
            <h2 id="delivery-boundaries-title">Inventory is not delivery proof</h2>
          </header>
          <div className={styles.gridFiveSeven}>
            <article className={styles.earnedCard} data-surface="driver-inventory">
              <p className={styles.eyebrow}>Source inventory</p>
              <h3>{driverSources.label}</h3>
              <p>{driverSources.body}</p>
              <FeatureBoundary feature={driverSources} />
            </article>
            <article className={styles.earnedCard} data-surface="protected-smb">
              <p className={styles.eyebrow}>Client-bound delivery</p>
              <h3>{protectedSmb.label}</h3>
              <p>{protectedSmb.body}</p>
              <FeatureBoundary feature={protectedSmb} />
            </article>
          </div>
          <div className={styles.sectionEvidence}>
            <EvidenceReferences references={deliveryEvidence} density="compact" />
          </div>
        </div>
      </section>

      <ProductDossier content={content} />
      <ReleaseAction content={content.releaseAction} />
    </main>
  );
}
