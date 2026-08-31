"use client";

import { RouteError } from "@/components/marketing/product-workflow/route-error";

type WorkflowErrorProps = Readonly<{
  error: Error & { digest?: string };
  reset: () => void;
}>;

export default function WorkflowError(props: WorkflowErrorProps) {
  return (
    <RouteError
      {...props}
      routeLabel="Workflow evidence"
      recoveryHref="/product"
      recoveryLabel="Return to the product overview"
    />
  );
}
