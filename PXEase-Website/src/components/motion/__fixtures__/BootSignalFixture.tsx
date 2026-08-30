import { BootSignalNarrative, type BootSignalStages } from "../BootSignalNarrative";

// integration-seam: W02 owns the production aperture components at
// @/components/brand/IPXEaseMark and @/components/brand/TopologyTrace.
// integration-seam: W04 owns production status/layout primitives under
// @/components/ui/*; this synthetic fixture remains test-only.
export const bootSignalFixtureStages = [
  {
    id: "discover",
    label: "Discover",
    description: "Identify synthetic source media and a bounded test network.",
    evidenceLabel: "Evidence",
    evidence: "Source identity recorded",
  },
  {
    id: "prepare",
    label: "Prepare",
    description: "Validate a test-only recipe before anything is published.",
    evidenceLabel: "Evidence",
    evidence: "Preparation checks complete",
  },
  {
    id: "publish",
    label: "Publish",
    description: "Expose one explicit synthetic boot choice for the fixture.",
    evidenceLabel: "Authority",
    evidence: "Router remains DHCP authority",
  },
  {
    id: "observe",
    label: "Observe",
    description: "Keep the outcome separate from desired and prepared state.",
    evidenceLabel: "Outcome",
    evidence: "Demonstration evidence received",
  },
] as const satisfies BootSignalStages;

export interface BootSignalFixtureProps {
  id?: string;
  className?: string;
}

export function BootSignalFixture({ id, className }: BootSignalFixtureProps) {
  return (
    <BootSignalNarrative
      {...(id === undefined ? {} : { id })}
      {...(className === undefined ? {} : { className })}
      eyebrow="Boot Signal"
      title="Follow one request from source to evidence."
      summary="A synthetic fixture proves the static reading order without representing product evidence."
      stages={bootSignalFixtureStages}
      signalAperture={
        <svg viewBox="0 0 240 180" focusable="false">
          <path
            d="M20 90h56l28-42 32 84 28-42h56"
            fill="none"
            stroke="currentColor"
            vectorEffect="non-scaling-stroke"
          />
        </svg>
      }
      productMedia={<div aria-label="Synthetic product preview">Product preview</div>}
      productMediaLayout="intrinsic"
      productMediaCaption="Product preview · synthetic test fixture, not release evidence"
    />
  );
}
