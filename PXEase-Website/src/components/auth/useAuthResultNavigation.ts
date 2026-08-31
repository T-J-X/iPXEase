"use client";

import { useEffect } from "react";

import { readAuthNavigationPath } from "./auth-result-data";

export function useAuthResultNavigation(result: unknown) {
  const navigationPath = readAuthNavigationPath(result);

  useEffect(() => {
    if (navigationPath) {
      window.location.replace(navigationPath);
    }
  }, [navigationPath]);

  return navigationPath;
}
