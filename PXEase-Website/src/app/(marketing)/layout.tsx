import type { ReactNode } from "react";

import { PublicRouteNavigation } from "@/components/site/PublicRouteNavigation";
import { SiteFooter } from "@/components/site/SiteFooter";

export default function MarketingLayout({ children }: Readonly<{ children: ReactNode }>) {
  return (
    <>
      <PublicRouteNavigation />
      {children}
      <SiteFooter />
    </>
  );
}
