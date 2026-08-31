// @vitest-environment jsdom

import { cleanup, render, screen, within } from "@testing-library/react";
import { afterEach, describe, expect, it } from "vitest";

import {
  BoundaryBand,
  BoundaryBandDetail,
  BoundaryBandRow,
  BoundaryBandTerm,
} from "../editorial/BoundaryBand";
import {
  EvidencePlate,
  EvidencePlateCaption,
  EvidencePlateExplanation,
  EvidencePlateFrame,
  EvidencePlateHeader,
  EvidencePlateLabel,
  EvidencePlateMedia,
} from "../editorial/EvidencePlate";
import { MediaObjectCard, MediaObjectLayout } from "../editorial/MediaObjectCard";
import { AtmosphereScene, LightScene, NearBlackScene, Scene, WhiteScene } from "../editorial/Scene";

afterEach(cleanup);

describe("Gatehouse editorial structures", () => {
  it("requires named questions and preserves explicit scene purpose and tone", () => {
    render(
      <>
        <Scene aria-labelledby="answer-title" purpose="answer" tone="light">
          <h2 id="answer-title">Can the router remain authoritative?</h2>
        </Scene>
        <NearBlackScene aria-labelledby="operation-title" purpose="operation">
          <h2 id="operation-title">What happens after explicit start?</h2>
        </NearBlackScene>
        <AtmosphereScene aria-labelledby="evidence-title" purpose="evidence">
          <h2 id="evidence-title">Which route is selected?</h2>
        </AtmosphereScene>
        <LightScene aria-labelledby="light-title" purpose="answer">
          <h2 id="light-title">Which support plane is selected?</h2>
        </LightScene>
        <WhiteScene aria-labelledby="decision-title" purpose="decision">
          <h2 id="decision-title">Is this publication decision reviewed?</h2>
        </WhiteScene>
      </>,
    );

    expect(
      screen.getByRole("region", {
        name: "Can the router remain authoritative?",
      }),
    ).toHaveAttribute("data-tone", "light");
    expect(
      screen.getByRole("region", {
        name: "What happens after explicit start?",
      }),
    ).toHaveAttribute("data-purpose", "operation");
    expect(
      screen.getByRole("region", {
        name: "What happens after explicit start?",
      }),
    ).toHaveAttribute("data-theme", "dark");
    expect(
      screen.getByRole("region", {
        name: "Is this publication decision reviewed?",
      }),
    ).toHaveAttribute("data-purpose", "decision");
    expect(screen.getByRole("region", { name: "Which route is selected?" })).not.toHaveAttribute(
      "data-theme",
    );
    expect(
      screen.getByRole("region", { name: "Which support plane is selected?" }),
    ).toHaveAttribute("data-theme", "light");
  });

  it("renders truth-labelled evidence as a figure with a text equivalent", () => {
    render(
      <EvidencePlate aria-labelledby="plate-caption" purpose="product">
        <EvidencePlateHeader>
          <EvidencePlateLabel state="current" />
          <EvidencePlateLabel state="concept">Concept · host context only</EvidencePlateLabel>
        </EvidencePlateHeader>
        <EvidencePlateMedia>
          <EvidencePlateFrame>
            <div>Selected interface en0</div>
          </EvidencePlateFrame>
        </EvidencePlateMedia>
        <EvidencePlateCaption id="plate-caption">
          Current product view captured 29 August 2026
        </EvidencePlateCaption>
        <EvidencePlateExplanation>
          The Mac hosts the control plane; a separate PC requests network boot.
        </EvidencePlateExplanation>
      </EvidencePlate>,
    );

    const figure = screen.getByRole("figure", {
      name: "Current product view captured 29 August 2026",
    });
    expect(figure).toHaveAttribute("data-purpose", "product");
    expect(figure).toHaveAttribute("data-theme", "light");
    expect(within(figure).getByText("Current product view")).toHaveAttribute(
      "data-state",
      "current",
    );
    expect(within(figure).getByText("Concept · host context only")).toHaveAttribute(
      "data-state",
      "concept",
    );
    expect(within(figure).getByText(/separate PC requests network boot/)).toBeTruthy();
  });

  it("uses native definition semantics for continuous authority rows", () => {
    const { container } = render(
      <BoundaryBand aria-label="Serving authority" purpose="authority">
        <BoundaryBandRow>
          <BoundaryBandTerm>Router</BoundaryBandTerm>
          <BoundaryBandDetail>Assigns the client address.</BoundaryBandDetail>
        </BoundaryBandRow>
        <BoundaryBandRow>
          <BoundaryBandTerm>Operator</BoundaryBandTerm>
          <BoundaryBandDetail>Starts and stops PXE explicitly.</BoundaryBandDetail>
        </BoundaryBandRow>
      </BoundaryBand>,
    );

    const band = container.querySelector("dl");
    expect(band).toHaveAttribute("aria-label", "Serving authority");
    expect(band).toHaveAttribute("data-purpose", "authority");
    expect(band?.querySelectorAll("dt")).toHaveLength(2);
    expect(band?.querySelectorAll("dd")).toHaveLength(2);
  });

  it("requires earned media, semantic purpose, varied scale, and accessible card names", () => {
    render(
      <MediaObjectLayout aria-label="Earned workflow and evidence objects">
        <MediaObjectCard
          aria-labelledby="workflow-object-title"
          caption="Conceptual Mac-hosted workflow with a separate boot client."
          crop="start"
          media={<div aria-hidden="true">Diagram geometry</div>}
          mediaLayout="intrinsic"
          presentation="media"
          purpose="workflow"
          scale="wide"
        >
          <h2 id="workflow-object-title">Protected source access</h2>
          <p>Review the source before starting scoped serving.</p>
        </MediaObjectCard>
        <MediaObjectCard
          aria-labelledby="evidence-object-title"
          caption="Current product evidence for one qualified path."
          media={<div aria-hidden="true">Evidence geometry</div>}
          mediaLayout="crop"
          presentation="dossier"
          purpose="evidence"
          scale="standard"
        >
          <h2 id="evidence-object-title">One qualified client path</h2>
          <p>The evidence states the separate PC and exact qualification boundary.</p>
        </MediaObjectCard>
        <MediaObjectCard
          aria-labelledby="action-object-title"
          caption="Conceptual profile decision."
          href="#action-object-title"
          media={<div aria-hidden="true">Profile geometry</div>}
          mediaLayout="intrinsic"
          presentation="media"
          purpose="action"
          scale="standard"
        >
          <h2 id="action-object-title">Review this profile</h2>
        </MediaObjectCard>
      </MediaObjectLayout>,
    );

    const layout = screen.getByRole("region", {
      name: "Earned workflow and evidence objects",
    });
    const cards = within(layout).getAllByRole("article");
    const workflow = within(layout).getByRole("article", {
      name: "Protected source access",
    });
    const evidence = within(layout).getByRole("article", {
      name: "One qualified client path",
    });

    expect(cards).toHaveLength(3);
    expect(workflow).toHaveAttribute("data-purpose", "workflow");
    expect(workflow).toHaveAttribute("data-scale", "wide");
    expect(workflow).toHaveAttribute("data-crop", "start");
    expect(workflow).toHaveAttribute("data-media-layout", "intrinsic");
    expect(workflow).not.toHaveAttribute("data-theme");
    expect(evidence).toHaveAttribute("data-purpose", "evidence");
    expect(evidence).toHaveAttribute("data-scale", "standard");
    expect(evidence).toHaveAttribute("data-media-layout", "crop");
    expect(evidence).not.toHaveAttribute("data-theme");
    expect(evidence).toHaveAttribute("data-presentation", "dossier");
    expect(within(layout).getByRole("link", { name: "Review this profile" })).toHaveAttribute(
      "href",
      "#action-object-title",
    );
    const mediaFigure = within(workflow).getByRole("figure");
    expect(within(mediaFigure).getByText(/Conceptual Mac-hosted workflow/).tagName).toBe(
      "FIGCAPTION",
    );
  });
});
