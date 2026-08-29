import type { Metadata } from "next";

import { getOrganisationRuntime } from "@/features/organisations/server/runtime";
import { OrganisationAccountView } from "@/features/organisations/ui/OrganisationAccountView";

export const dynamic = "force-dynamic";
export const revalidate = 0;
export const fetchCache = "force-no-store";

// cspell:ignore noarchive
export const metadata: Metadata = {
  title: "Organisation account | IPXEase",
  description: "Manage your IPXEase organisation, members, roles, and invitations.",
  robots: { index: false, follow: false, noarchive: true },
};

export default async function OrganisationAccountPage() {
  const model = await getOrganisationRuntime().queries.getAccountPage();
  return <OrganisationAccountView model={model} />;
}
