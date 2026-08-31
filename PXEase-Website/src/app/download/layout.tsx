import type { ReactNode } from "react";

import { SiteFooter } from "@/components/site/SiteFooter";

export default function DownloadLayout({ children }: Readonly<{ children: ReactNode }>) {
  return (
    <>
      {children}
      <SiteFooter />
    </>
  );
}
