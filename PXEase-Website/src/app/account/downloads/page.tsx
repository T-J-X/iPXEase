import type { Metadata } from "next";

import { AccountAccessStateView } from "@/components/account/access-state";
import { AccountDownloads } from "@/components/account/downloads-view";
import { issueAccountDownloadAction } from "@/components/account/server/download-actions";
import { toDownloadsPageModel } from "@/components/account/server/download-presentation";
import { getCurrentAccountDownload } from "@/features/releases/public/account-download-actions";

export const metadata: Metadata = {
  title: "Downloads · Account",
};

export default async function AccountDownloadsPage() {
  const result = toDownloadsPageModel(await getCurrentAccountDownload());

  if (result.state === "access") {
    return <AccountAccessStateView state={result.access} />;
  }

  return (
    <AccountDownloads
      issueDownloadAction={issueAccountDownloadAction}
      model={result.model}
    />
  );
}
