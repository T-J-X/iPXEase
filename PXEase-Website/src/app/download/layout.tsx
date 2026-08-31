import type { ReactNode } from "react";

import { PublicRouteNavigation } from "@/components/site/PublicRouteNavigation";
import { SiteFooter } from "@/components/site/SiteFooter";

export default function DownloadLayout({ children }: Readonly<{ children: ReactNode }>) {
  return (
    <>
      <PublicRouteNavigation />
      {children}
      <SiteFooter />
    </>
  );
}
