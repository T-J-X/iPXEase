// @vitest-environment jsdom

import { cleanup, render, screen, within } from "@testing-library/react";
import { afterEach, describe, expect, it } from "vitest";

import { ControlBoundaryMatrix } from "../marketing/ControlBoundaryMatrix";
import { EvidenceChapter, MediaLeadingEvidenceChapter } from "../marketing/EvidenceChapter";
import { OperationalLedger, OperationalLedgerStep } from "../marketing/OperationalLedger";
import { ReleaseCTA } from "../marketing/ReleaseCTA";
import { RequirementsTranscript } from "../marketing/RequirementsTranscript";
import { ShortAnswerSlab } from "../marketing/ShortAnswerSlab";
import { SignalAperture } from "../marketing/SignalAperture";

afterEach(cleanup);

describe("marketing composition contracts", () => {
  it("preserves heading hierarchy, native tables, and optional slot boundaries", () => {
    render(
      <>
        <SignalAperture
          actions={<a href="#next">Continue</a>}
          description="Synthetic signal description."
          eyebrow="Signal"
          releaseStatus={<span>Fixture</span>}
          signal={<span>Packet edge</span>}
          title="Inspect the first packet"
        />
        <ShortAnswerSlab
          answer="No router authority is replaced."
          detail="The operator retains control."
          evidence={<span>Boundary recorded</span>}
          eyebrow="Short answer"
        />
        <OperationalLedger
          eyebrow="Ledger"
          intro="One explicit operational step."
          title="Review the serving boundary"
        >
          <OperationalLedgerStep
            authority="Operator"
            blockedState="No interface"
            evidence="Route scope"
            input="Interface choice"
            nextAction="Review plan"
            number="01"
            title="Select interface"
          />
        </OperationalLedger>
        <EvidenceChapter
          body={<p>Copy-leading body without topology.</p>}
          eyebrow="Evidence"
          media={<span>Observed packet</span>}
          title="Explain the observation"
        />
        <MediaLeadingEvidenceChapter
          body={<p>Media-leading body.</p>}
          eyebrow="Evidence"
          headingLevel="h3"
          media={<span>Topology capture</span>}
          title="Lead with the capture"
          topology={<span>Topology stated</span>}
        />
        <ControlBoundaryMatrix
          boundaries={[
            {
              id: "address",
              operator: "Selects scope",
              product: "Prepares response",
              router: "Assigns address",
              subject: "Address authority",
            },
          ]}
          eyebrow="Matrix"
          intro="Authority stays explicit."
          title="Control boundaries"
        />
        <RequirementsTranscript
          eyebrow="Requirements"
          intro="Evidence remains optional."
          items={[
            {
              id: "port",
              label: "UDP 4011",
              state: "success",
              status: "Available",
              value: "No listener detected",
            },
          ]}
          title="Preflight transcript"
        />
        <ReleaseCTA
          description="A single primary action remains valid."
          eyebrow="Release"
          primaryAction={<a href="#release">Inspect release</a>}
          status={<span>Catalogue only</span>}
          title="Continue with evidence"
        />
      </>,
    );

    expect(
      screen.getByRole("heading", {
        level: 1,
        name: "Inspect the first packet",
      }),
    ).toBeTruthy();
    expect(screen.getByText("Synthetic signal description.").closest("header")).toHaveAttribute(
      "data-theme",
      "light",
    );
    expect(
      screen.getByText("No router authority is replaced.").closest("[data-theme]"),
    ).toHaveAttribute("data-theme", "dark");
    expect(
      screen.getByRole("heading", {
        level: 2,
        name: "Review the serving boundary",
      }),
    ).toBeTruthy();
    expect(screen.getByRole("heading", { level: 3, name: "Select interface" })).toBeTruthy();
    expect(
      screen.getByRole("heading", {
        level: 2,
        name: "Explain the observation",
      }),
    ).toBeTruthy();
    expect(screen.getByRole("heading", { level: 3, name: "Lead with the capture" })).toBeTruthy();
    expect(
      screen.getByText("Copy-leading body without topology.").closest("article"),
    ).toHaveAttribute("data-theme", "light");
    expect(screen.getByText("Media-leading body.").closest("article")).toHaveAttribute(
      "data-theme",
      "dark",
    );
    expect(screen.getByText("Topology stated")).toBeTruthy();

    const matrix = screen.getByRole("table");
    expect(within(matrix).getByRole("rowheader", { name: "Address authority" })).toBeTruthy();
    expect(within(matrix).getAllByRole("columnheader")).toHaveLength(4);
    expect(screen.getByText("No listener detected")).toBeTruthy();
    expect(screen.queryByText("Requirement evidence")).toBeNull();
    expect(screen.getByRole("link", { name: "Inspect release" })).toHaveAttribute(
      "href",
      "#release",
    );
    expect(
      screen.getByRole("link", { name: "Inspect release" }).closest("section"),
    ).toHaveAttribute("data-publication-gate", "");
    expect(
      screen.getByRole("link", { name: "Inspect release" }).closest("section"),
    ).toHaveAttribute("data-theme", "dark");
  });
});
