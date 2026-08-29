"use client";

import { PrimaryButton } from "@/components/ui/Button";
import { PageContainer } from "@/components/ui/Container";
import { Notice } from "@/components/ui/Notice";

export default function DownloadError(props: Readonly<{ reset: () => void }>) {
  return (
    <main id="main-content">
      <PageContainer>
        <Notice
          action={
            <PrimaryButton onClick={props.reset}>Try again</PrimaryButton>
          }
          live="assertive"
          title="Release status is temporarily unavailable"
          tone="warning"
        >
          No download is offered while the release record cannot be verified.
        </Notice>
      </PageContainer>
    </main>
  );
}
