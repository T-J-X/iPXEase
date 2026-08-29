import type { Metadata } from "next";

import { getOrganisationRuntime } from "@/features/organisations/server/runtime";
import { OrganisationBillingView } from "@/features/organisations/ui/OrganisationBillingView";

export const dynamic = "force-dynamic";
export const revalidate = 0;
export const fetchCache = "force-no-store";

// cspell:ignore noarchive
export const metadata: Metadata = {
  title: "Organisation billing | IPXEase",
  description: "View authorised IPXEase Business billing information.",
  robots: { index: false, follow: false, noarchive: true },
};

export default async function OrganisationBillingPage() {
  const model = await getOrganisationRuntime().queries.getBillingPage();
  return <OrganisationBillingView model={model} />;
}
