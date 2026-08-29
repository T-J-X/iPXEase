import type { Metadata } from "next";

import { AccountAccessStateView } from "@/components/account/access-state";
import { AccountProfile } from "@/components/account/profile-view";
import {
  requestAccountEmailChangeAction,
  updateAccountProfileAction,
} from "@/components/account/server/auth-actions";
import { toProfilePageModel } from "@/components/account/server/auth-results";
import { readProfile } from "@/features/auth/public/profile";

export const metadata: Metadata = {
  title: "Profile · Account",
};

export default async function AccountProfilePage() {
  const result = toProfilePageModel(await readProfile(), "/account/profile");

  if (result.state === "access") {
    return <AccountAccessStateView state={result.access} />;
  }

  return (
    <AccountProfile
      beginEmailChangeAction={requestAccountEmailChangeAction}
      profile={result.model}
      updateProfileAction={updateAccountProfileAction}
    />
  );
}
