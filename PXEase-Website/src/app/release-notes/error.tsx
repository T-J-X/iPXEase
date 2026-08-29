"use client";

import { PrimaryButton } from "@/components/ui/Button";
import { PageContainer } from "@/components/ui/Container";
import { Notice } from "@/components/ui/Notice";

export default function ReleaseNotesError(
  props: Readonly<{ reset: () => void }>,
) {
  return (
    <main id="main-content">
      <PageContainer>
        <Notice
          action={
            <PrimaryButton onClick={props.reset}>Try again</PrimaryButton>
          }
          live="assertive"
          title="Release notes are temporarily unavailable"
          tone="warning"
        >
          No unapproved release information is shown as a fallback.
        </Notice>
      </PageContainer>
    </main>
  );
}
