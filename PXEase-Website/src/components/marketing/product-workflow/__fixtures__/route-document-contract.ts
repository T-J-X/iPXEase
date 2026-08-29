import type { Metadata } from "next";

import type {
  ProductExperienceModel,
  WorkflowExperienceModel,
} from "./content-contract";

// Integration seam: test-only route-document double for W03
// `@/content/routes`; it is never imported by production code.

export type JsonLdPrimitive = string | number | boolean | null;

export type JsonLdValue =
  | JsonLdPrimitive
  | { readonly [key: string]: JsonLdValue }
  | readonly JsonLdValue[];

export type ProductRouteDocument = Readonly<{
  metadata: Metadata;
  structuredData: readonly JsonLdValue[];
  content: ProductExperienceModel;
}>;

export type WorkflowRouteDocument = Readonly<{
  metadata: Metadata;
  structuredData: readonly JsonLdValue[];
  content: WorkflowExperienceModel;
}>;
