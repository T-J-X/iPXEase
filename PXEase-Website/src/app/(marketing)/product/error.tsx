"use client";

import { RouteError } from "@/components/marketing/product-workflow/route-error";

type ProductErrorProps = Readonly<{
  error: Error & { digest?: string };
  reset: () => void;
}>;

export default function ProductError(props: ProductErrorProps) {
  return (
    <RouteError
      {...props}
      routeLabel="Product evidence"
      recoveryHref="/support"
      recoveryLabel="Open support"
    />
  );
}
