import type { Metadata } from "next";
import { notFound } from "next/navigation";

import {
  createRouteMetadata,
  LegalDocumentView,
  resolveLegalPublication,
  ThirdPartyNoticesView,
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
import {
  selectThirdPartyNoticePublication,
  thirdPartyNoticeRouteCopy,
} from "@/content/third-party-notices";

type LegalPageProps = Readonly<{
  params: Promise<Readonly<{ slug: string }>>;
}>;

export const dynamicParams = false;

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

  if (slug === "third-party-notices") {
    const publication = selectThirdPartyNoticePublication();
    const sourceMetadata = createRouteMetadata(publication.routeId);

    return {
      ...sourceMetadata,
      robots:
        publication.status === "approved"
          ? { index: true, follow: true }
          : { index: false, follow: false, nocache: true },
    };
  }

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

  if (slug === "third-party-notices") {
    const publication = selectThirdPartyNoticePublication();
    const approved = publication.status === "approved";

    return (
      <TrustPageShell
        eyebrow={thirdPartyNoticeRouteCopy.eyebrow}
        intro={thirdPartyNoticeRouteCopy.summary}
        statusDetail={`Version ${document.version}`}
        statusLabel={approved ? "Approved" : thirdPartyNoticeRouteCopy.statusLabel}
        statusRole="publication"
        statusState={approved ? "success" : "warning"}
        title={thirdPartyNoticeRouteCopy.title}
      >
        <ThirdPartyNoticesView document={document} publication={publication} />
      </TrustPageShell>
    );
  }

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
