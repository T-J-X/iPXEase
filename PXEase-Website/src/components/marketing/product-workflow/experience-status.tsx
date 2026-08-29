import type { ReactNode } from "react";

import { StatusLabel, type StatusState } from "@/components/ui/StatusLabel";

type ExperienceStatusProps = Readonly<{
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

export function ExperienceStatus({ label, tone }: ExperienceStatusProps) {
  return <StatusLabel label={label} state={statusStateForTone(tone)} />;
}
