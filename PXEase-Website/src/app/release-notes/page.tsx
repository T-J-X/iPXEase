import type { Metadata } from "next";

import { listReleaseNotes, releaseSeoMetadata } from "@/content/releases";
import { resolveRoutePath } from "@/content/routes";
import { ReleaseNotesIndex } from "@/features/releases/components/release-pages";

export const metadata: Metadata = {
  title: releaseSeoMetadata.releaseNotes.title,
  description: releaseSeoMetadata.releaseNotes.description,
  alternates: { canonical: releaseSeoMetadata.releaseNotes.canonicalPath },
};

export default function ReleaseNotesPage() {
  return (
    <ReleaseNotesIndex
      entries={listReleaseNotes()}
      downloadHref={resolveRoutePath("download")}
    />
  );
}
