import { AuthorityToClientMap } from "@/components/brand/AuthorityToClientMap";

import {
  BootSignalNarrative,
  type BootSignalStages,
  type BootSignalTerminal,
} from "../BootSignalNarrative";

export const bootSignalFixtureStages = [
  {
    id: "discover",
    label: "Select the source",
    description: "Choose prepared media and a bounded network in the Mac control plane.",
    evidenceLabel: "Input",
    evidence: "Source identity and network boundary recorded",
  },
  {
    id: "prepare",
    label: "Prepare once",
    description: "Validate the selected profile before any route becomes active.",
    evidenceLabel: "Prepared state",
    evidence: "Profile checks complete before publication",
  },
  {
    id: "publish",
    label: "Publish explicitly",
    description: "Admit one active generation while the router keeps DHCP lease authority.",
    evidenceLabel: "Gate",
    evidence: "One selected Windows x86 route published",
  },
  {
    id: "observe",
    label: "Return the evidence",
    description: "Keep observed handoffs separate from desired and prepared state.",
    evidenceLabel: "Observed state",
    evidence: "Route-specific outcome returned to the Mac",
  },
] as const satisfies BootSignalStages;

export const bootSignalFixtureTerminal = {
  id: "stop-reconcile",
  label: "Stop and reconcile",
  description: "Close listeners and admitted resources, then retain the final cleanup evidence.",
  evidenceLabel: "Reconciled state",
  evidence: "Listener shutdown, temporary resource cleanup and final outcome retained",
} as const satisfies BootSignalTerminal;

export interface BootSignalFixtureProps {
  id?: string;
  className?: string;
}

export function BootSignalFixture({ id, className }: BootSignalFixtureProps) {
  const narrativeId = id ?? "boot-signal-narrative";

  return (
    <BootSignalNarrative
      id={narrativeId}
      {...(className === undefined ? {} : { className })}
      eyebrow="Publication trace"
      title="The Mac GUI turns one prepared profile into an evidenced route."
      summary="Select and prepare in the native control plane, cross one explicit Publish gate, follow one Windows or Linux route, return the evidence, then Stop and reconcile every admitted resource."
      stages={bootSignalFixtureStages}
      terminal={bootSignalFixtureTerminal}
      hardwareContext={
        <AuthorityToClientMap
          describedBy={`${narrativeId}-summary`}
          hostContext="laptop"
          labelledBy={`${narrativeId}-heading`}
          selectedRoute="windows"
        />
      }
    />
  );
}
