import type { SVGProps } from "react";

import { classNames } from "./classNames";
import styles from "./brand.module.css";

export type BootSignalStage = "discover" | "observe" | "prepare" | "publish";
export type EvidenceOutcome = "blocked" | "observed" | "pending" | "proven";

type TracePresentationProps = Omit<
  SVGProps<SVGSVGElement>,
  | "aria-describedby"
  | "aria-hidden"
  | "aria-label"
  | "aria-labelledby"
  | "children"
  | "focusable"
  | "role"
  | "tabIndex"
  | "viewBox"
>;

export interface TopologyTraceProps extends TracePresentationProps {
  /** Concise equivalent text. Complex instances also need a visible figcaption or details table. */
  label?: string;
  outcome?: EvidenceOutcome;
  stage?: BootSignalStage;
}

interface TraceModel {
  accessibility: { kind: "decorative" } | { kind: "labelled"; label: string };
  className: string | undefined;
  layout: "compact" | "horizontal";
  outcome: EvidenceOutcome;
  props: TracePresentationProps;
  stage: BootSignalStage;
}

const stageLabel: Record<BootSignalStage, string> = {
  discover: "Discover",
  prepare: "Prepare",
  publish: "Publish",
  observe: "Observe",
};

const stages: Array<{ detail: string; id: BootSignalStage; label: string }> = [
  { detail: "SOURCE + CONTEXT", id: "discover", label: stageLabel.discover },
  { detail: "VALIDATION BOUNDED", id: "prepare", label: stageLabel.prepare },
  { detail: "EXPLICIT ACTION", id: "publish", label: stageLabel.publish },
  { detail: "CLIENT EVIDENCE", id: "observe", label: stageLabel.observe },
];

const stageOrder: Record<BootSignalStage, number> = {
  discover: 0,
  prepare: 1,
  publish: 2,
  observe: 3,
};

const outcomeText: Record<EvidenceOutcome, string> = {
  blocked: "BLOCKED",
  observed: "EVIDENCE OBSERVED",
  pending: "AWAITING EVIDENCE",
  proven: "PROVEN",
};

const outcomeSentence: Record<EvidenceOutcome, string> = {
  blocked: "blocked",
  observed: "supported by observed evidence, but not proven",
  pending: "awaiting evidence",
  proven: "proven",
};

const horizontalPositions: Record<BootSignalStage, number> = {
  discover: 112,
  prepare: 357,
  publish: 602,
  observe: 848,
};

const horizontalLinks = [
  [112, 357],
  [357, 602],
  [602, 848],
] as const;

const compactPositions: Record<BootSignalStage, number> = {
  discover: 92,
  prepare: 252,
  publish: 412,
  observe: 572,
};

const compactLinks = [
  [92, 252],
  [252, 412],
  [412, 572],
] as const;

function stateForStation(index: number, stage: BootSignalStage, outcome: EvidenceOutcome) {
  if (index < stageOrder[stage]) return "reached";
  if (index > stageOrder[stage]) return "pending";
  if (index === 3) return outcome;
  return "current";
}

function defaultTraceLabel(stage: BootSignalStage, outcome: EvidenceOutcome) {
  if (stage === "observe") {
    return `Boot Signal route: Discover, Prepare, and Publish reached; Observe is ${outcomeSentence[outcome]}.`;
  }

  const current = stageLabel[stage];
  return `Boot Signal route: ${current} is current; later stages are pending.`;
}

function StationGlyph({ id }: { id: BootSignalStage }) {
  if (id === "discover") return <circle className={styles.traceGlyphFill} r="6" />;
  if (id === "prepare")
    return <path className={styles.traceGlyphFill} d="m-8 0 8-8 8 8-8 8-8-8Z" />;
  if (id === "publish") {
    return (
      <path
        className={styles.traceGlyphStroke}
        d="M-7-10v20m14-20v20M-7-4h10M-3 3H7"
        fill="none"
        strokeLinecap="round"
        strokeWidth="2"
      />
    );
  }
  return (
    <>
      <circle className={styles.traceGlyphStroke} r="10" fill="none" strokeWidth="2" />
      <rect className={styles.traceGlyphFill} x="-3" y="-3" width="6" height="6" />
    </>
  );
}

function HorizontalTrace({ outcome, stage }: Pick<TraceModel, "outcome" | "stage">) {
  return (
    <>
      <rect className={styles.traceField} width="960" height="240" rx="18" />
      {horizontalLinks.map(([start, end], index) => (
        <line
          className={styles.traceLink}
          data-state={index < stageOrder[stage] ? "reached" : "pending"}
          key={start}
          x1={start + 24}
          x2={end - 24}
          y1="96"
          y2="96"
        />
      ))}
      {stages.map((station, index) => {
        const state = stateForStation(index, stage, outcome);
        return (
          <g
            className={styles.traceStation}
            data-stage={station.id}
            data-state={state}
            key={station.id}
            transform={`translate(${horizontalPositions[station.id]} 96)`}
          >
            <circle className={styles.traceNode} r="24" />
            <StationGlyph id={station.id} />
            <text className={styles.traceTitle} textAnchor="middle" x="0" y="57">
              {station.label}
            </text>
            <text className={styles.traceDetail} textAnchor="middle" x="0" y="79">
              {station.id === "observe" ? outcomeText[outcome] : station.detail}
            </text>
          </g>
        );
      })}
    </>
  );
}

function CompactTrace({ outcome, stage }: Pick<TraceModel, "outcome" | "stage">) {
  return (
    <>
      <rect className={styles.traceField} width="320" height="680" rx="18" />
      {compactLinks.map(([start, end], index) => (
        <line
          className={styles.traceLink}
          data-state={index < stageOrder[stage] ? "reached" : "pending"}
          key={start}
          x1="72"
          x2="72"
          y1={start + 22}
          y2={end - 22}
        />
      ))}
      {stages.map((station, index) => {
        const state = stateForStation(index, stage, outcome);
        return (
          <g
            className={styles.traceStation}
            data-stage={station.id}
            data-state={state}
            key={station.id}
            transform={`translate(72 ${compactPositions[station.id]})`}
          >
            <circle className={styles.traceNode} r="22" />
            <StationGlyph id={station.id} />
            <text className={styles.traceTitleCompact} x="48" y="-3">
              {station.label}
            </text>
            <text className={styles.traceDetailCompact} x="48" y="18">
              {station.id === "observe" ? outcomeText[outcome] : station.detail}
            </text>
          </g>
        );
      })}
    </>
  );
}

function TraceSvg({ accessibility, className, layout, outcome, props, stage }: TraceModel) {
  const accessibilityProps =
    accessibility.kind === "decorative"
      ? { "aria-hidden": true as const, focusable: false as const }
      : { "aria-label": accessibility.label, role: "img" as const };
  return (
    <svg
      {...props}
      {...accessibilityProps}
      className={classNames(styles.trace, className)}
      viewBox={layout === "compact" ? "0 0 320 680" : "0 0 960 240"}
    >
      {layout === "compact" ? (
        <CompactTrace outcome={outcome} stage={stage} />
      ) : (
        <HorizontalTrace outcome={outcome} stage={stage} />
      )}
    </svg>
  );
}

/** Meaningful horizontal Boot Signal route for wide compositions. */
export function TopologyTrace({
  className,
  label,
  outcome = "pending",
  stage = "discover",
  ...props
}: TopologyTraceProps = {}) {
  return (
    <TraceSvg
      accessibility={{
        kind: "labelled",
        label: label ?? defaultTraceLabel(stage, outcome),
      }}
      className={className}
      layout="horizontal"
      outcome={outcome}
      props={props}
      stage={stage}
    />
  );
}

/** Meaningful vertical Boot Signal route for compact compositions and reflow. */
export function CompactTopologyTrace({
  className,
  label,
  outcome = "pending",
  stage = "discover",
  ...props
}: TopologyTraceProps = {}) {
  return (
    <TraceSvg
      accessibility={{
        kind: "labelled",
        label: label ?? defaultTraceLabel(stage, outcome),
      }}
      className={className}
      layout="compact"
      outcome={outcome}
      props={props}
      stage={stage}
    />
  );
}

/** Decorative wide route. Nearby text must communicate every meaningful stage and state. */
export function DecorativeTopologyTrace({
  className,
  outcome = "pending",
  stage = "discover",
  ...props
}: Omit<TopologyTraceProps, "label">) {
  return (
    <TraceSvg
      accessibility={{ kind: "decorative" }}
      className={className}
      layout="horizontal"
      outcome={outcome}
      props={props}
      stage={stage}
    />
  );
}

/** Decorative compact route. Nearby text must communicate every meaningful stage and state. */
export function DecorativeCompactTopologyTrace({
  className,
  outcome = "pending",
  stage = "discover",
  ...props
}: Omit<TopologyTraceProps, "label">) {
  return (
    <TraceSvg
      accessibility={{ kind: "decorative" }}
      className={className}
      layout="compact"
      outcome={outcome}
      props={props}
      stage={stage}
    />
  );
}
