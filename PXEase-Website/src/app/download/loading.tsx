import { PageContainer } from "@/components/ui/Container";
import { SkeletonBlock, SkeletonText } from "@/components/ui/Skeleton";
import { ContentStack } from "@/components/ui/Stack";

export default function DownloadLoading() {
  return (
    <main
      id="main-content"
      aria-busy="true"
      aria-label="Loading release status"
    >
      <PageContainer>
        <ContentStack>
          <SkeletonText aria-hidden="true" />
          <SkeletonBlock aria-hidden="true" />
          <p className="sr-only">Loading release status…</p>
        </ContentStack>
      </PageContainer>
    </main>
  );
}
