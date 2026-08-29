import { z } from "zod";

const ISO_DATE_PATTERN = /^\d{4}-\d{2}-\d{2}$/;
const ISO_DATE_TIME_PATTERN =
  /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{3})?(?:Z|[+-]\d{2}:\d{2})$/;

export const nonEmptyStringSchema = z.string().trim().min(1);

export const isoDateSchema = z
  .string()
  .regex(ISO_DATE_PATTERN, "Expected an ISO 8601 calendar date");

export const isoDateTimeSchema = z
  .string()
  .regex(ISO_DATE_TIME_PATTERN, "Expected an ISO 8601 timestamp with an offset");

export const httpsUrlSchema = z
  .string()
  .url()
  .refine((value) => value.startsWith("https://"), "Expected an HTTPS URL");

export const publicPathSchema = z
  .string()
  .startsWith("/")
  .refine((value) => !value.includes("//"), "Public paths cannot contain //")
  .refine((value) => !value.includes(".."), "Public paths cannot traverse directories");

export const repositoryPathSchema = z
  .string()
  .trim()
  .min(1)
  .refine((value) => !value.startsWith("/"), "Repository paths must be relative")
  .refine((value) => !value.includes("\\"), "Repository paths use forward slashes")
  .refine(
    (value) => !value.split("/").includes(".."),
    "Repository paths cannot traverse directories",
  );

export const claimIdSchema = z.string().regex(/^claim-[a-z0-9]+(?:-[a-z0-9]+)*$/);
export const evidenceIdSchema = z.string().regex(/^evidence-[a-z0-9]+(?:-[a-z0-9]+)*$/);
export const mediaIdSchema = z.string().regex(/^media-[a-z0-9]+(?:-[a-z0-9]+)*$/);
export const faqIdSchema = z.string().regex(/^faq-[a-z0-9]+(?:-[a-z0-9]+)*$/);

export const claimBoundCopySchema = z
  .object({
    text: nonEmptyStringSchema,
    claimIds: z.array(claimIdSchema).min(1),
  })
  .strict();

export type ClaimBoundCopy = z.infer<typeof claimBoundCopySchema>;

export function isAfter(left: string, right: string): boolean {
  return Date.parse(left) > Date.parse(right);
}

export function isExpired(expiresAt: string, at: Date): boolean {
  return Date.parse(expiresAt) <= at.getTime();
}
