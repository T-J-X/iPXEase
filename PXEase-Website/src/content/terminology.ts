import { z } from "zod";

import { nonEmptyStringSchema } from "./schema";

export const terminologyEntrySchema = z.strictObject({
  term: nonEmptyStringSchema,
  definition: nonEmptyStringSchema,
  use: nonEmptyStringSchema,
  avoid: z.array(nonEmptyStringSchema),
});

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
    term: "Mac host",
    definition:
      "The Mac running the native IPXEase control plane and network-boot delivery services.",
    use: "Pair the Mac host with x86 PC clients and router-owned DHCP leases.",
    avoid: ["Mac PXE client", "Mac-to-Mac network boot"],
  },
  {
    term: "private universal binaries",
    definition: "The private Build 97 app and helper contain arm64 and x86_64 slices.",
    use: "Describe binary identity separately from Intel-host acceptance and public release.",
    avoid: ["Intel Macs are supported", "public universal release"],
  },
  {
    term: "qualified route",
    definition:
      "An exact operating-system, image, firmware, topology and outcome combination backed by retained evidence.",
    use: "Name the exact Ubuntu or Windows QEMU UEFI route whenever qualification is claimed.",
    avoid: ["all Windows", "all Linux", "broad compatibility"],
  },
  {
    term: "Secure Boot",
    definition:
      "A staged trust path whose current positive qualification remains open and unsupported for production.",
    use: "Label Secure Boot Staged / Action Required and keep the production boundary explicit.",
    avoid: ["supports Secure Boot", "Secure Boot ready"],
  },
  {
    term: "product preview",
    definition: "A reviewed conceptual diagram, not a verified native screenshot.",
    use: "Label the current diagram Product preview · conceptual workflow.",
    avoid: ["product screenshot", "current app screen"],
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
    z.strictObject({
      id: nonEmptyStringSchema,
      pattern: nonEmptyStringSchema,
      reason: nonEmptyStringSchema,
      historicalCitationAllowed: z.boolean(),
    }),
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
      reason: "Only the named attended and unattended routes are qualified.",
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
    {
      id: "novelty-first",
      pattern: "the first GUI",
      reason: "Comparative novelty is not supported by primary evidence.",
      historicalCitationAllowed: true,
    },
    {
      id: "novelty-only",
      pattern: "the only GUI",
      reason: "Comparative exclusivity is not supported by primary evidence.",
      historicalCitationAllowed: true,
    },
    {
      id: "mac-pxe-client",
      pattern: "Mac PXE client",
      reason: "The reviewed architecture defines the Mac as host and x86 PCs as clients.",
      historicalCitationAllowed: false,
    },
    {
      id: "mac-to-mac-boot",
      pattern: "Mac-to-Mac network boot",
      reason: "No reviewed current contract supports this route.",
      historicalCitationAllowed: true,
    },
    {
      id: "blanket-windows",
      pattern: "all Windows",
      reason: "Only the named Windows QEMU UEFI route is qualified.",
      historicalCitationAllowed: false,
    },
    {
      id: "blanket-linux",
      pattern: "all Linux",
      reason: "Only the named Ubuntu QEMU UEFI route is qualified.",
      historicalCitationAllowed: false,
    },
    {
      id: "intel-host-inference",
      pattern: "supports Intel Macs",
      reason: "Universal binary slices do not establish Intel-host acceptance.",
      historicalCitationAllowed: false,
    },
    {
      id: "secure-boot-support",
      pattern: "supports Secure Boot",
      reason: "Secure Boot remains staged, open and unsupported for production.",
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
