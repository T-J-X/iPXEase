"use client";

import { track } from "@vercel/analytics";

import { classifyPublicTelemetryPath } from "./route-policy";

export type PublicAnalyticsEvent =
  | {
      readonly name: "download_cta_selected";
      readonly properties: {
        readonly placement: "download" | "hero" | "navigation";
      };
    }
  | {
      readonly name: "pricing_cta_selected";
      readonly properties: {
        readonly placement: "business" | "pricing" | "product";
      };
    }
  | {
      readonly name: "support_article_opened";
      readonly properties: {
        readonly topic: "boot" | "licensing" | "network" | "setup";
      };
    };

export function trackPublicEvent(event: PublicAnalyticsEvent): boolean {
  if (typeof window === "undefined") return false;

  const decision = classifyPublicTelemetryPath(window.location.pathname);
  if (!decision.allowed || !decision.route) return false;

  track(event.name, {
    ...event.properties,
    route: decision.route,
  });
  return true;
}
