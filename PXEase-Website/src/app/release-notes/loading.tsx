import { PageContainer } from "@/components/ui/Container";
import { SkeletonBlock, SkeletonText } from "@/components/ui/Skeleton";
import { ContentStack } from "@/components/ui/Stack";

export default function ReleaseNotesLoading() {
  return (
    <main id="main-content" aria-busy="true" aria-label="Loading release notes">
      <PageContainer>
        <ContentStack>
          <SkeletonText aria-hidden="true" />
          <SkeletonBlock aria-hidden="true" />
          <p className="sr-only">Loading release notes…</p>
        </ContentStack>
      </PageContainer>
    </main>
  );
}
