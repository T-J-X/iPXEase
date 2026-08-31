"use client";

import { RouteErrorState } from "@/components/error-states/RouteErrorState";

export default function LegalError({
  error,
  reset,
}: {
  readonly error: Error & { readonly digest?: string };
  readonly reset: () => void;
}) {
  return (
    <RouteErrorState
      component="ui"
      description="The legal publication record could not be verified, so no draft or stale text was substituted."
      error={error}
      retry={reset}
      routeClass="public"
      supportHref="/support"
      title="Legal publication stopped safely"
    />
  );
}
