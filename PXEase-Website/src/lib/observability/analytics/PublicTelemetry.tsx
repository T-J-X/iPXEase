"use client";

import { Analytics, type BeforeSendEvent } from "@vercel/analytics/next";
import { SpeedInsights } from "@vercel/speed-insights/next";
import { usePathname } from "next/navigation";

import {
  classifyPublicTelemetryPath,
  filterPublicTelemetryEvent,
} from "./route-policy";

export interface PublicTelemetryProps {
  /** Defaults closed until the owner accepts the vendor privacy and residency terms. */
  readonly enabled?: boolean;
}

function currentOrigin(): string {
  return typeof window === "undefined"
    ? "https://invalid.local"
    : window.location.origin;
}

export function PublicTelemetry({ enabled = false }: PublicTelemetryProps) {
  const pathname = usePathname();
  const decision = classifyPublicTelemetryPath(pathname);

  if (!enabled || !decision.allowed || !decision.route) return null;

  return (
    <>
      <Analytics
        debug={false}
        beforeSend={(event: BeforeSendEvent) =>
          filterPublicTelemetryEvent(
            event,
            currentOrigin(),
          ) as BeforeSendEvent | null
        }
      />
      <SpeedInsights
        debug={false}
        sampleRate={0.1}
        beforeSend={(event) =>
          filterPublicTelemetryEvent(event, currentOrigin())
        }
      />
    </>
  );
}
