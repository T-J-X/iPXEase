import type { ReactNode } from "react";

import type { StatusState } from "@/components/ui/StatusLabel";

export type ExperienceStatusProps = Readonly<{
  label: ReactNode;
  tone: string;
}>;

export function statusStateForTone(tone: string): StatusState {
  switch (tone) {
    case "verified":
      return "success";
    case "attention":
      return "warning";
    case "blocked":
    case "unavailable":
      return "danger";
    case "signal":
      return "signal";
    default:
      return "neutral";
  }
}
