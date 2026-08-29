import { z } from "zod";

import { nonEmptyStringSchema } from "./schema";

export const terminologyEntrySchema = z
  .object({
    term: nonEmptyStringSchema,
    definition: nonEmptyStringSchema,
    use: nonEmptyStringSchema,
    avoid: z.array(nonEmptyStringSchema),
  })
  .strict();

export const terminologyDictionary = z.array(terminologyEntrySchema).parse([
  {
    term: "IPXEase",
    definition: "The exact current product name.",
    use: "Write IPXEase with this capitalisation in all customer copy.",
    avoid: ["Former product names", "Spaced variants"],
  },
  {
    term: "network boot",
    definition: "The general workflow; use the hyphenated form only as a compound modifier.",
    use: "Write network boot as a noun and network-boot workflow as a modifier.",
    avoid: ["magic boot", "zero-touch deployment"],
  },
  {
    term: "ProxyDHCP",
    definition: "Boot discovery information supplied without taking over DHCP address leases.",
    use: "Pair the term with the router's continuing DHCP authority.",
    avoid: ["DHCP replacement", "takes over your router"],
  },
  {
    term: "active Mac",
    definition: "A Mac that currently consumes one activation under the reviewed licence policy.",
    use: "Use active Mac only with the exact plan limit.",
    avoid: ["unlimited devices", "seat"],
  },
  {
    term: "Personal Perpetual",
    definition: "The owner-approved current-major right with 12 months of updates.",
    use: "Explain the current-major and update boundary whenever space permits.",
    avoid: ["lifetime", "updates forever"],
  },
  {
    term: "evidence",
    definition: "A current retained observation or approved record supporting a bounded statement.",
    use: "Name which state or outcome the evidence supports.",
    avoid: ["proof"],
  },
  {
    term: "planned",
    definition: "An owner-approved direction that is not a current capability.",
    use: "Keep planned rights visibly separate from included rights.",
    avoid: ["coming soon"],
  },
]);

export const forbiddenCustomerClaims = z
  .array(
    z
      .object({
        id: nonEmptyStringSchema,
        pattern: nonEmptyStringSchema,
        reason: nonEmptyStringSchema,
        historicalCitationAllowed: z.boolean(),
      })
      .strict(),
  )
  .parse([
    {
      id: "lifetime",
      pattern: "lifetime",
      reason: "Personal is a perpetual current-major right, not a lifetime promise.",
      historicalCitationAllowed: false,
    },
    {
      id: "broad-support",
      pattern: "supports all",
      reason: "Broad client compatibility is not qualified.",
      historicalCitationAllowed: false,
    },
    {
      id: "one-click",
      pattern: "one-click",
      reason: "The workflow has explicit boundaries and must not be trivialised.",
      historicalCitationAllowed: false,
    },
    {
      id: "zero-touch",
      pattern: "zero-touch",
      reason: "Automated installation is not qualified.",
      historicalCitationAllowed: false,
    },
    {
      id: "guaranteed",
      pattern: "guaranteed",
      reason: "No universal outcome or service promise is approved.",
      historicalCitationAllowed: false,
    },
    {
      id: "always-secure",
      pattern: "secure by default",
      reason: "Security must be described through specific evidence and trust boundaries.",
      historicalCitationAllowed: false,
    },
    {
      id: "fake-social-proof",
      pattern: "trusted by",
      reason: "No adoption or testimonial evidence exists.",
      historicalCitationAllowed: false,
    },
  ]);

export type ForbiddenCustomerClaimMatch = {
  id: string;
  pattern: string;
  reason: string;
};

export function findForbiddenCustomerClaims(
  source: string,
  options: { historicalCitation?: boolean } = {},
): ForbiddenCustomerClaimMatch[] {
  const normalised = source.toLocaleLowerCase("en-GB");
  return forbiddenCustomerClaims
    .filter((entry) => {
      if (options.historicalCitation && entry.historicalCitationAllowed) return false;
      return normalised.includes(entry.pattern.toLocaleLowerCase("en-GB"));
    })
    .map(({ id, pattern, reason }) => ({ id, pattern, reason }));
}
