"use client";

import { CommercialRouteError } from "@/components/marketing/pricing/CommercialRouteError";

export default function PricingError({ reset }: { reset: () => void }) {
  return (
    <CommercialRouteError
      description="The plan catalogue could not be shown. No purchase has been started."
      reset={reset}
      title="Pricing is temporarily unavailable"
    />
  );
}
