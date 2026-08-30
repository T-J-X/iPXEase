// @vitest-environment jsdom

import { cleanup, fireEvent, render, screen } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";

import { semanticTokens, tokenValue } from "../../../styles/tokens";
import { Cluster } from "../Cluster";
import { Container, PageContainer, ReadingContainer, WideContainer } from "../Container";
import { Divider } from "../Divider";
import { AutoGrid, EditorialGrid, Grid, RecordGrid, SplitGrid } from "../Grid";
import { IconButton } from "../IconButton";
import { LinkButton } from "../LinkButton";
import { AccountSection, EditorialSection, Section } from "../Section";
import { Skeleton, SkeletonBlock, SkeletonCircle, SkeletonText } from "../Skeleton";
import { CompactStack, ContentStack, ControlStack, SectionStack, Stack } from "../Stack";
import { Tooltip } from "../Tooltip";
import { CompactBreak, DesktopBreak, TabletBreak, TypeBreak, WideBreak } from "../TypeBreak";

afterEach(cleanup);

describe("layout primitive families", () => {
  it("maps every named layout export to its semantic data contract", () => {
    const { container } = render(
      <>
        <Container data-testid="container-default" />
        <PageContainer data-testid="container-page" />
        <WideContainer data-testid="container-wide" />
        <ReadingContainer data-testid="container-reading" />
        <Section data-testid="section-default" />
        <EditorialSection data-testid="section-editorial" />
        <AccountSection data-testid="section-account" />
        <Stack data-testid="stack-default" />
        <CompactStack data-testid="stack-compact" />
        <ControlStack data-testid="stack-control" />
        <ContentStack data-testid="stack-content" />
        <SectionStack data-testid="stack-section" />
        <Cluster align="end" data-testid="cluster" gap="content" justify="between" />
        <Grid data-testid="grid-default" />
        <AutoGrid data-testid="grid-auto" />
        <SplitGrid data-testid="grid-split" />
        <EditorialGrid data-testid="grid-editorial" />
        <RecordGrid data-testid="grid-records" />
        <Divider aria-label="Evidence boundary" />
        <TypeBreak at="tablet" />
        <CompactBreak />
        <TabletBreak />
        <DesktopBreak />
        <WideBreak />
      </>,
    );

    expect(screen.getByTestId("container-default")).toHaveAttribute("data-size", "page");
    expect(screen.getByTestId("container-wide")).toHaveAttribute("data-size", "wide");
    expect(screen.getByTestId("container-reading")).toHaveAttribute("data-size", "reading");
    expect(screen.getByTestId("section-default")).toHaveAttribute("data-surface", "plain");
    expect(screen.getByTestId("section-editorial")).toHaveAttribute("data-surface", "plain");
    expect(screen.getByTestId("section-account")).toHaveAttribute("data-surface", "account");
    expect(screen.getByTestId("stack-default")).toHaveAttribute("data-gap", "content");
    expect(screen.getByTestId("stack-compact")).toHaveAttribute("data-gap", "compact");
    expect(screen.getByTestId("stack-control")).toHaveAttribute("data-gap", "control");
    expect(screen.getByTestId("stack-section")).toHaveAttribute("data-gap", "section");
    expect(screen.getByTestId("cluster")).toHaveAttribute("data-align", "end");
    expect(screen.getByTestId("cluster")).toHaveAttribute("data-justify", "between");
    expect(screen.getByTestId("grid-default")).toHaveAttribute("data-layout", "plain");
    expect(screen.getByTestId("grid-auto")).toHaveAttribute("data-layout", "auto");
    expect(screen.getByTestId("grid-split")).toHaveAttribute("data-layout", "split");
    expect(screen.getByTestId("grid-editorial")).toHaveAttribute("data-layout", "editorial");
    expect(screen.getByTestId("grid-records")).toHaveAttribute("data-layout", "records");
    expect(screen.getByRole("separator", { name: "Evidence boundary" })).toBeTruthy();
    expect(container.querySelectorAll("br[data-ipx-break]")).toHaveLength(5);
  });
});

describe("small control and loading primitives", () => {
  it("preserves native control behavior and decorative loading semantics", () => {
    const onClick = vi.fn<() => void>();
    render(
      <>
        <IconButton label="Inspect packet" onClick={onClick}>
          <span aria-hidden="true">↗</span>
        </IconButton>
        <LinkButton href="#evidence" onClick={onClick} tabIndex={0}>
          Evidence
        </LinkButton>
        <Tooltip content="Synthetic explanation" id="tooltip-end" placement="block-end">
          <button type="button">Explain</button>
        </Tooltip>
        <Skeleton data-testid="skeleton-default" />
        <SkeletonText data-testid="skeleton-text" />
        <SkeletonBlock data-testid="skeleton-block" />
        <SkeletonCircle data-testid="skeleton-circle" />
      </>,
    );

    fireEvent.click(screen.getByRole("button", { name: "Inspect packet" }));
    fireEvent.click(screen.getByRole("link", { name: "Evidence" }));

    expect(onClick).toHaveBeenCalledTimes(2);
    expect(screen.getByRole("link", { name: "Evidence" })).toHaveAttribute("tabindex", "0");
    expect(screen.getByRole("button", { name: "Explain" })).toHaveAttribute(
      "aria-describedby",
      "tooltip-end",
    );
    expect(screen.getByRole("tooltip").parentElement).toHaveAttribute(
      "data-placement",
      "block-end",
    );
    expect(screen.getByTestId("skeleton-default")).toHaveAttribute("data-shape", "text");
    expect(screen.getByTestId("skeleton-text")).toHaveAttribute("aria-hidden", "true");
    expect(screen.getByTestId("skeleton-block")).toHaveAttribute("data-shape", "block");
    expect(screen.getByTestId("skeleton-circle")).toHaveAttribute("data-shape", "circle");
    expect(tokenValue(semanticTokens.page)).toBe("var(--ipx-color-page)");
  });
});
