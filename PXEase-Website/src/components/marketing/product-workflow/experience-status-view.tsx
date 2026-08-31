import { StatusLabel } from "@/components/ui/StatusLabel";

import { statusStateForTone, type ExperienceStatusProps } from "./experience-status-model";

export function ExperienceStatus({ label, tone }: ExperienceStatusProps) {
  return <StatusLabel label={label} state={statusStateForTone(tone)} />;
}
