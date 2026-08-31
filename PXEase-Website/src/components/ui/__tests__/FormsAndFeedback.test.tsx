// @vitest-environment jsdom

import { cleanup, fireEvent, render, screen, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";

import { Checkbox } from "../Checkbox";
import { CodeField } from "../CodeField";
import { ErrorSummary } from "../ErrorSummary";
import { EvidenceList } from "../EvidenceList";
import { DangerNotice, InfoNotice, SuccessNotice, WarningNotice } from "../Notice";
import { DeterminateProgress, IndeterminateProgress, ProgressState } from "../ProgressState";
import { RadioGroup } from "../RadioGroup";
import { Select } from "../Select";
import { StatusLabel } from "../StatusLabel";

afterEach(cleanup);

describe("form primitive recovery semantics", () => {
  it("deduplicates checkbox descriptions and preserves caller ARIA state", () => {
    render(
      <>
        <Checkbox
          aria-describedby="external-description consent-hint"
          error="Confirm the synthetic notice choice."
          hint="No service is contacted."
          id="consent"
          label="Send completion notice"
          name="consent"
        />
        <Checkbox
          aria-errormessage="server-choice-error"
          aria-invalid="false"
          id="plain-choice"
          label="Keep local evidence"
          name="plainChoice"
        />
      </>,
    );

    const invalidChoice = screen.getByRole("checkbox", {
      name: /^Send completion notice/,
    });
    expect(invalidChoice.getAttribute("aria-describedby")?.split(" ")).toEqual([
      "external-description",
      "consent-hint",
      "consent-error",
    ]);
    expect(invalidChoice).toHaveAttribute("aria-errormessage", "consent-error");
    expect(invalidChoice).toHaveAttribute("aria-invalid", "true");

    const plainChoice = screen.getByRole("checkbox", {
      name: "Keep local evidence",
    });
    expect(plainChoice).not.toHaveAttribute("aria-describedby");
    expect(plainChoice).toHaveAttribute("aria-errormessage", "server-choice-error");
    expect(plainChoice).toHaveAttribute("aria-invalid", "false");
  });

  it("configures code and select controls from their declared purpose", () => {
    render(
      <>
        <CodeField id="one-time" label="One-time code" name="oneTime" purpose="one-time-code" />
        <CodeField id="recovery" label="Recovery code" name="recovery" purpose="recovery-code" />
        <Select
          autoComplete="country-name"
          error="Select an available region."
          id="region"
          label="Region"
          name="region"
          options={[
            { disabled: true, label: "Unavailable", value: "none" },
            { label: "United Kingdom", value: "gb" },
          ]}
          required
        />
      </>,
    );

    expect(screen.getByLabelText("One-time code")).toHaveAttribute("autocomplete", "one-time-code");
    expect(screen.getByLabelText("One-time code")).toHaveAttribute("inputmode", "numeric");
    expect(screen.getByLabelText("Recovery code")).toHaveAttribute("autocomplete", "off");
    expect(screen.getByLabelText("Recovery code")).toHaveAttribute("inputmode", "text");
    expect(screen.getByRole("option", { name: "Unavailable" })).toBeDisabled();
    expect(screen.getByLabelText("Region")).toHaveAttribute("aria-invalid", "true");
  });

  it("links an error summary and supports controlled radio options", () => {
    const onChange = vi.fn<() => void>();
    const { container, rerender } = render(<ErrorSummary errors={[]} />);

    expect(container).toBeEmptyDOMElement();

    rerender(
      <>
        <ErrorSummary
          errors={[{ fieldId: "mode-manual", message: "Choose a completion mode." }]}
          title="Resolve this choice"
        />
        <RadioGroup
          error="Choose an available mode."
          hint="The operator remains in control."
          id="mode"
          legend="Completion mode"
          name="mode"
          onChange={onChange}
          options={[
            { id: "manual", label: "Manual", value: "manual" },
            {
              description: "Continue after explicit approval.",
              id: "reviewed",
              label: "Reviewed continuation",
              value: "reviewed",
            },
          ]}
          required
          value="manual"
        />
      </>,
    );

    expect(screen.getByRole("heading", { level: 2, name: "Resolve this choice" })).toBeTruthy();
    expect(screen.getByRole("link", { name: "Choose a completion mode." })).toHaveAttribute(
      "href",
      "#mode-manual",
    );
    expect(screen.getByRole("radio", { name: "Manual" })).toBeChecked();
    expect(screen.getByRole("group", { name: "Completion mode" })).toHaveAttribute(
      "aria-describedby",
      "mode-hint mode-error",
    );
    fireEvent.click(screen.getByRole("radio", { name: /Reviewed continuation/ }));
    expect(onChange).toHaveBeenCalledOnce();
  });

  it("lets an uncontrolled radio group own selection after its default", () => {
    const onChange = vi.fn<() => void>();

    render(
      <RadioGroup
        defaultValue="manual"
        id="uncontrolled-mode"
        legend="Uncontrolled completion mode"
        name="uncontrolledMode"
        onChange={onChange}
        options={[
          { id: "manual", label: "Manual review", value: "manual" },
          { id: "reviewed", label: "Reviewed continuation", value: "reviewed" },
        ]}
      />,
    );

    const manual = screen.getByRole("radio", { name: "Manual review" });
    const reviewed = screen.getByRole("radio", {
      name: "Reviewed continuation",
    });
    expect(manual).toBeChecked();
    expect(reviewed).not.toBeChecked();

    fireEvent.click(reviewed);
    expect(manual).not.toBeChecked();
    expect(reviewed).toBeChecked();
    expect(onChange).toHaveBeenCalledOnce();
  });
});

describe("feedback and evidence states", () => {
  it("separates visual tone, live urgency, detail, and optional evidence", () => {
    render(
      <>
        <InfoNotice
          action={<button type="button">Read method</button>}
          live="polite"
          title="Informational"
        >
          Synthetic method detail.
        </InfoNotice>
        <SuccessNotice title="Recorded" />
        <WarningNotice title="Review required" />
        <DangerNotice live="assertive" title="Verification failed" />
        <StatusLabel label="Ready" state="info" />
        <StatusLabel label="Authority bounded" state="authority" />
        <StatusLabel label="Observation current" state="current" />
        <StatusLabel label="Route qualified" state="qualified" />
        <StatusLabel label="Operator action required" state="action-required" />
        <StatusLabel label="Route failed" state="failure" />
        <StatusLabel label="Legacy signal" state="signal" />
        <StatusLabel detail="Candidate rc.4" label="Qualified" live="polite" state="success" />
        <EvidenceList
          aria-label="Evidence items"
          items={[
            { id: "plain", label: "Plain value", value: "Recorded" },
            {
              id: "status",
              label: "Status value",
              status: "Observed",
              value: "Synthetic probe",
            },
          ]}
        />
      </>,
    );

    const infoNotice = screen.getByText("Informational").closest('[role="status"]');
    if (!(infoNotice instanceof HTMLElement)) {
      throw new Error("Expected the polite notice to expose status semantics");
    }
    expect(infoNotice).toHaveAttribute("data-tone", "info");
    expect(within(infoNotice).getByRole("button", { name: "Read method" })).toBeTruthy();

    const dangerNotice = screen.getByText("Verification failed").closest('[role="alert"]');
    expect(dangerNotice).toHaveAttribute("data-tone", "danger");
    expect(screen.getByText("Ready").closest("[data-state]")).toHaveAttribute("data-state", "info");
    expect(screen.getByText("Observation current").closest("[data-state]")).toHaveAttribute(
      "data-state",
      "current",
    );
    expect(screen.getByText("Authority bounded").closest("[data-state]")).toHaveAttribute(
      "data-state",
      "authority",
    );
    expect(screen.getByText("Route qualified").closest("[data-state]")).toHaveAttribute(
      "data-state",
      "qualified",
    );
    expect(screen.getByText("Legacy signal").closest("[data-state]")).toHaveAttribute(
      "data-state",
      "signal",
    );
    expect(screen.getByText("Candidate rc.4")).toBeTruthy();
    expect(screen.getByRole("list", { name: "Evidence items" }).children).toHaveLength(2);
    expect(screen.getByText("Observed").closest("[data-state]")).toHaveAttribute(
      "data-state",
      "neutral",
    );
  });

  it("clamps determinate progress and labels indeterminate work", () => {
    render(
      <>
        <DeterminateProgress label="Above maximum" max={10} value={15} valueLabel="Complete" />
        <ProgressState kind="determinate" label="Below minimum" max={-1} value={-4} />
        <IndeterminateProgress label="Waiting for evidence" valueLabel="Still working" />
      </>,
    );

    expect(screen.getByRole("progressbar", { name: "Above maximum" })).toHaveAttribute(
      "value",
      "10",
    );
    expect(screen.getByRole("progressbar", { name: "Above maximum" })).toHaveAttribute(
      "aria-valuetext",
      "Complete",
    );
    expect(screen.getByRole("progressbar", { name: "Below minimum" })).toHaveAttribute(
      "max",
      "100",
    );
    expect(screen.getByRole("progressbar", { name: "Below minimum" })).toHaveAttribute(
      "value",
      "0",
    );
    expect(screen.getByRole("progressbar", { name: "Waiting for evidence" })).not.toHaveAttribute(
      "value",
    );
    expect(screen.getByText("Still working")).toBeTruthy();
  });
});
