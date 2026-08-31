import type { Metadata } from "next";

import { listReleaseNotes, releaseSeoMetadata } from "@/content/releases";
import { resolveRoutePath } from "@/content/routes";
import { canonicalOrigin } from "@/content/seo";
import { ReleaseNotesIndex } from "@/features/releases/components/release-pages";

export const metadata: Metadata = {
  title: releaseSeoMetadata.releaseNotes.title,
  description: releaseSeoMetadata.releaseNotes.description,
  alternates: {
    canonical: new URL(releaseSeoMetadata.releaseNotes.canonicalPath, canonicalOrigin).toString(),
  },
};

export default function ReleaseNotesPage() {
  return (
    <ReleaseNotesIndex entries={listReleaseNotes()} downloadHref={resolveRoutePath("download")} />
  );
}
