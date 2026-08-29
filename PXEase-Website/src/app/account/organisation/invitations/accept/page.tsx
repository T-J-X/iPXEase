import type { Metadata } from "next";

import { InvitationAcceptanceView } from "@/features/organisations/ui/InvitationAcceptanceView";

export const dynamic = "force-dynamic";
export const revalidate = 0;
export const fetchCache = "force-no-store";

// cspell:ignore noarchive
export const metadata: Metadata = {
  title: "Organisation invitation | IPXEase",
  description: "Accept an IPXEase organisation invitation.",
  robots: { index: false, follow: false, noarchive: true },
  referrer: "no-referrer",
};

type InvitationSearchParams = Record<string, string | readonly string[] | undefined>;

function invitationReference(searchParams: InvitationSearchParams): string {
  const keys = Object.keys(searchParams);
  const token = searchParams.token;
  return keys.length === 1 &&
    keys[0] === "token" &&
    typeof token === "string" &&
    token.length >= 32 &&
    token.length <= 200 &&
    /^[A-Za-z0-9._~-]+={0,2}$/u.test(token)
    ? token
    : "";
}

export default async function OrganisationInvitationPage({
  searchParams,
}: {
  searchParams: Promise<InvitationSearchParams>;
}) {
  return <InvitationAcceptanceView invitationRef={invitationReference(await searchParams)} />;
}
