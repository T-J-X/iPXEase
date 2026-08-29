"use client";

import { CommercialRouteError } from "@/components/marketing/pricing/CommercialRouteError";

export default function BusinessError({ reset }: { reset: () => void }) {
  return (
    <CommercialRouteError
      description="The business plan details could not be shown. No request or purchase has been submitted."
      reset={reset}
      title="Business information is temporarily unavailable"
    />
  );
}
