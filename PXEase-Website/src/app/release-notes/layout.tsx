import type { ReactNode } from "react";

import { SiteFooter } from "@/components/site/SiteFooter";

export default function ReleaseNotesLayout({ children }: Readonly<{ children: ReactNode }>) {
  return (
    <>
      {children}
      <SiteFooter />
    </>
  );
}
