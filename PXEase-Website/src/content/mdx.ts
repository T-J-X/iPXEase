import { z } from "zod";

import { claimIdSchema, evidenceIdSchema, nonEmptyStringSchema } from "./schema";

export const releaseNoteFrontmatterSchema = z
  .object({
    slug: z.string().regex(/^[a-z0-9]+(?:[.-][a-z0-9]+)*$/),
    title: nonEmptyStringSchema,
    status: z.enum(["draft", "approved", "withdrawn"]),
    claimIds: z.array(claimIdSchema).min(1),
    evidenceIds: z.array(evidenceIdSchema).min(1),
  })
  .strict();

export type ReleaseNoteFrontmatter = z.infer<typeof releaseNoteFrontmatterSchema>;

export const releaseNoteMdxComponentAllowlist = [
  "EvidenceList",
  "KnownLimitations",
  "ReleaseCallout",
] as const;

export type ReleaseNoteMdxComponent = (typeof releaseNoteMdxComponentAllowlist)[number];
const releaseNoteMdxComponentSchema = z.enum(releaseNoteMdxComponentAllowlist);

const FORBIDDEN_MDX_PATTERNS = [
  { label: "ES module import", pattern: /^\s*import\s/m },
  { label: "ES module export", pattern: /^\s*export\s/m },
  { label: "script element", pattern: /<\s*script\b/i },
  { label: "style element", pattern: /<\s*style\b/i },
  { label: "embedded frame", pattern: /<\s*(?:iframe|object|embed)\b/i },
  { label: "inline event handler", pattern: /\son[a-z]+\s*=/i },
  { label: "executable URL", pattern: /(?:javascript|vbscript|data)\s*:/i },
  { label: "MDX expression", pattern: /[{}]/ },
] as const;

export type MdxValidationResult =
  { valid: true; components: ReleaseNoteMdxComponent[] } | { valid: false; errors: string[] };

export function validateReleaseNoteMdx(source: string): MdxValidationResult {
  const errors = FORBIDDEN_MDX_PATTERNS.filter(({ pattern }) => pattern.test(source)).map(
    ({ label }) => `${label} is not allowed in release-note MDX`,
  );
  const componentNames = [...source.matchAll(/<\/?([A-Z][A-Za-z0-9]*)\b/g)]
    .map((match) => match[1])
    .filter((component): component is string => component !== undefined);
  const uniqueComponents = [...new Set(componentNames)];
  const components: ReleaseNoteMdxComponent[] = [];
  for (const component of uniqueComponents) {
    const parsedComponent = releaseNoteMdxComponentSchema.safeParse(component);
    if (!parsedComponent.success) {
      errors.push(`MDX component ${component} is not on the release-note allowlist`);
    } else {
      components.push(parsedComponent.data);
    }
  }
  if (errors.length > 0) return { valid: false, errors };
  return {
    valid: true,
    components,
  };
}
