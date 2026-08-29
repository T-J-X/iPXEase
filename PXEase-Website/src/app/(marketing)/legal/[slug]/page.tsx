import type { Metadata } from "next";
import { notFound } from "next/navigation";

import {
  createRouteMetadata,
  LegalDocumentView,
  resolveLegalPublication,
  TrustPageShell,
} from "@/components/marketing/trust-support-legal";
import {
  getApprovedLegalDocument,
  getLegalDocument,
  legalDocuments,
  legalDocumentSlugSchema,
  type LegalDocumentSlug,
} from "@/content/legal";
import { getRoute } from "@/content/routes";

type LegalPageProps = Readonly<{
  params: Promise<Readonly<{ slug: string }>>;
}>;

function parseSlug(value: string): LegalDocumentSlug {
  const parsed = legalDocumentSlugSchema.safeParse(value);
  if (!parsed.success) notFound();
  return parsed.data;
}

export function generateStaticParams() {
  return legalDocuments.map(({ slug }) => ({ slug }));
}

export async function generateMetadata({ params }: LegalPageProps): Promise<Metadata> {
  const { slug: candidate } = await params;
  const slug = parseSlug(candidate);
  const document = getLegalDocument(slug);
  const currentApproval = getApprovedLegalDocument(slug, new Date());

  // integration-seam: W03 must provide version-bound approved body content.
  const publication = resolveLegalPublication(document, currentApproval, false);
  const sourceMetadata = createRouteMetadata(document.routeId);

  return {
    ...sourceMetadata,
    robots: publication.publish
      ? { index: true, follow: true }
      : { index: false, follow: true, nocache: true },
  };
}

export default async function LegalPage({ params }: LegalPageProps) {
  const { slug: candidate } = await params;
  const slug = parseSlug(candidate);
  const document = getLegalDocument(slug);
  const approvedDocument = getApprovedLegalDocument(slug, new Date());

  return (
    <TrustPageShell
      eyebrow="Legal publication"
      intro={getRoute(document.routeId).purpose}
      statusDetail={`Version ${document.version}`}
      statusLabel={approvedDocument ? "Approved" : "Unavailable"}
      statusState={approvedDocument ? "success" : "warning"}
      title={document.title}
    >
      <LegalDocumentView approvedDocument={approvedDocument} document={document} />
    </TrustPageShell>
  );
}
