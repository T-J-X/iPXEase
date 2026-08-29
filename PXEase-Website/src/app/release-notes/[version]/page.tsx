import type { Metadata } from "next";
import { notFound } from "next/navigation";

import {
  getReleaseNoteByVersion,
  listReleaseNotes,
  releaseEvidenceLabels,
} from "@/content/releases";
import { resolveRoutePath } from "@/content/routes";
import { ReleaseNoteDetail } from "@/features/releases/components/release-pages";

interface ReleaseNotePageProps {
  readonly params: Promise<Readonly<{ version: string }>>;
}

export function generateStaticParams() {
  return listReleaseNotes().map((entry) => ({ version: entry.slug }));
}

export async function generateMetadata(
  props: ReleaseNotePageProps,
): Promise<Metadata> {
  const { version } = await props.params;
  const entry = getReleaseNoteByVersion(version);
  if (entry === null) return { robots: { index: false, follow: false } };
  return {
    title: entry.seo.title,
    description: entry.seo.description,
    alternates: {
      canonical: resolveRoutePath("release-note", { version: entry.slug }),
    },
    robots: { index: entry.seo.index, follow: entry.seo.index },
  };
}

export default async function ReleaseNotePage(props: ReleaseNotePageProps) {
  const { version } = await props.params;
  const entry = getReleaseNoteByVersion(version);
  if (entry === null) notFound();
  return (
    <ReleaseNoteDetail
      entry={entry}
      evidenceLabels={releaseEvidenceLabels}
      downloadHref={resolveRoutePath("download")}
      indexHref={resolveRoutePath("release-notes")}
    />
  );
}
