"use client";

import { RouteErrorState } from "@/components/error-states/RouteErrorState";

export default function SupportError({
  error,
  reset,
}: {
  readonly error: Error & { readonly digest?: string };
  readonly reset: () => void;
}) {
  return (
    <RouteErrorState
      component="support"
      description="The support route stopped without exposing form details or account state."
      error={error}
      errorCode="support_submission_failed"
      retry={reset}
      routeClass="support-sensitive"
      supportHref="/support"
      title="Support stopped safely"
    />
  );
}
