"use client";

import { useEffect, useState, type FormEvent, type FormEventHandler } from "react";

import { normaliseAuthActionResult, type AuthActionView } from "./auth-action-view";

const offlineView: AuthActionView = {
  status: "error",
  problem: "offline",
  fieldErrors: {},
};

export function useOfflineAwareAuthView(result: unknown): {
  onSubmit: FormEventHandler<HTMLFormElement>;
  view: AuthActionView;
} {
  const [offlineAttempt, setOfflineAttempt] = useState<Readonly<{ result: unknown }> | undefined>();
  const isOfflineForCurrentResult =
    offlineAttempt !== undefined && offlineAttempt.result === result;

  useEffect(() => {
    function markOffline() {
      setOfflineAttempt({ result });
    }

    function markOnline() {
      setOfflineAttempt(undefined);
    }

    window.addEventListener("offline", markOffline);
    window.addEventListener("online", markOnline);

    return () => {
      window.removeEventListener("offline", markOffline);
      window.removeEventListener("online", markOnline);
    };
  }, [result]);

  function handleSubmit(event: FormEvent<HTMLFormElement>) {
    if (!navigator.onLine) {
      event.preventDefault();
      setOfflineAttempt({ result });
      return;
    }

    setOfflineAttempt(undefined);
  }

  return {
    onSubmit: handleSubmit,
    view: isOfflineForCurrentResult ? offlineView : normaliseAuthActionResult(result),
  };
}
