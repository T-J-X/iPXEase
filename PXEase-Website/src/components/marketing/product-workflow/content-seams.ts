import { productPage, workflowPage } from "@/content/routes";

// W03 integration seam: @/content/routes is the sole production source for
// reviewed route copy. Its records must already be resolved through the current
// claim, media, and release selectors before they reach W09 presentation code.
export const productRouteDocument = productPage;
export const workflowRouteDocument = workflowPage;

export type ProductRouteDocument = typeof productRouteDocument;
export type WorkflowRouteDocument = typeof workflowRouteDocument;
export type ProductExperienceModel = ProductRouteDocument["content"];
export type WorkflowExperienceModel = WorkflowRouteDocument["content"];

export type EvidenceReference =
  | ProductExperienceModel["hero"]["evidence"][number]
  | WorkflowExperienceModel["hero"]["evidence"][number];
export type ProductMedia =
  | ProductExperienceModel["hero"]["media"]
  | WorkflowExperienceModel["hero"]["media"]
  | WorkflowExperienceModel["chapters"]["items"][number]["media"];
export type ProductPreviewMedia = Extract<
  ProductMedia,
  { kind: "product-preview" | "diagram" }
>;
export type VerifiedScreenshotMedia = Extract<
  ProductMedia,
  { kind: "verified-screenshot" }
>;
export type PreviewField =
  ProductPreviewMedia["panels"][number]["fields"][number];
export type ActionLink =
  | ProductExperienceModel["hero"]["primaryAction"]
  | WorkflowExperienceModel["hero"]["primaryAction"]
  | ProductExperienceModel["releaseAction"]["primaryAction"]
  | WorkflowExperienceModel["releaseAction"]["primaryAction"];
export type ExperienceHero =
  ProductExperienceModel["hero"] | WorkflowExperienceModel["hero"];
export type ReleaseCallToAction =
  | ProductExperienceModel["releaseAction"]
  | WorkflowExperienceModel["releaseAction"];
export type RequirementsContent =
  | ProductExperienceModel["requirements"]
  | WorkflowExperienceModel["requirements"];
export type SectionHeading =
  | ProductExperienceModel["shortAnswer"]["heading"]
  | WorkflowExperienceModel["ledger"]["heading"];
export type TrustDestination =
  | ProductExperienceModel["trustDestinations"][number]
  | WorkflowExperienceModel["trustDestinations"][number];
