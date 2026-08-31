"use client";

import { RouteErrorState } from "@/components/error-states/RouteErrorState";

export default function SecurityError({
  error,
  reset,
}: {
  readonly error: Error & { readonly digest?: string };
  readonly reset: () => void;
}) {
  return (
    <RouteErrorState
      component="security"
      description="Current security evidence could not be shown. No stale claim was substituted."
      error={error}
      retry={reset}
      routeClass="public"
      supportHref="/support"
      title="Security evidence stopped safely"
    />
  );
}
