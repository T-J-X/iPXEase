"use client";

import { AccountErrorView } from "@/components/account/error-view";

export default function AccountError({
  error,
  reset,
}: {
  readonly error: Error & { readonly digest?: string };
  readonly reset: () => void;
}) {
  return <AccountErrorView error={error} reset={reset} />;
}
