import type { Metadata } from "next";
import { headers } from "next/headers";
import { notFound } from "next/navigation";
import type { ReactNode } from "react";

// cspell:words noarchive noimageindex

import { AccountShell } from "@/components/account/account-shell";
import { evaluateSensitiveRequest } from "@/lib/security/cache-policy";

export const metadata: Metadata = {
  title: "Account",
  description: "Manage your IPXEase account, licence and security.",
  robots: {
    follow: false,
    index: false,
    googleBot: {
      follow: false,
      index: false,
      noarchive: true,
      noimageindex: true,
      nosnippet: true,
    },
  },
};

// Account projections are principal-scoped. No route in this subtree may be
// statically generated or reused across authenticated requests.
export const dynamic = "force-dynamic";
export const revalidate = 0;

export default async function AccountLayout({ children }: Readonly<{ children: ReactNode }>) {
  const requestDecision = evaluateSensitiveRequest(await headers());
  if (!requestDecision.allowed) {
    // Stop speculative RSC/router requests before any principal-scoped child
    // query runs. Root integration separately applies the full no-store policy.
    notFound();
  }

  return <AccountShell>{children}</AccountShell>;
}
