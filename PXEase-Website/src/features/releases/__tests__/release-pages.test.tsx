// @vitest-environment jsdom

import { cleanup, fireEvent, render, screen } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";

import {
  releaseCtas,
  releaseDownloadCopy,
  releaseEvidenceLabels,
  releaseNoteEntries,
} from "@/content/releases";

import DownloadError from "../../../app/download/error";
import DownloadLoading from "../../../app/download/loading";
import ReleaseNotesError from "../../../app/release-notes/error";
import ReleaseNotesLoading from "../../../app/release-notes/loading";
import { createAvailableReleaseFixture } from "../__fixtures__/release-fixtures";
import {
  DownloadExperience,
  ReleaseNoteDetail,
  ReleaseNotesIndex,
  type ReleaseStateNoticePresentation,
} from "../components/release-pages";
import {
  toPublicReleaseMetadata,
  type PublicReleaseDTO,
  type PublicReleaseMetadata,
} from "../public/current-release";

afterEach(cleanup);

const REVIEWED_NOTICE: ReleaseStateNoticePresentation = Object.freeze({
  copy: Object.freeze({
    eyebrow: "Release review",
    heading: "Downloads paused for verification",
    summary: "The approved artifact is temporarily unavailable.",
    detail: "Verification is being repeated against the immutable artifact.",
    nextAction: "Check this page again after review.",
  }),
});

function copy(action: "download" | "release-updates" | "security-notice" = "download") {
  const primaryCta =
    action === "download"
      ? releaseCtas.available
      : action === "release-updates"
        ? releaseCtas.paused
        : releaseCtas.recalled;
  return Object.freeze({ ...releaseDownloadCopy, primaryCta });
}

function publishedRelease(
  state: "available" | "paused" | "recalled" = "available",
  options: Readonly<{ maximumMacOS?: string | null; sizeBytes?: number }> = {},
): PublicReleaseDTO {
  const metadata = toPublicReleaseMetadata(createAvailableReleaseFixture());
  const { maximumMacOS: _maximumMacOS, ...withoutMaximum } = metadata;
  const release: PublicReleaseMetadata =
    options.maximumMacOS === null
      ? Object.freeze({ ...withoutMaximum, sizeBytes: options.sizeBytes ?? metadata.sizeBytes })
      : Object.freeze({
          ...metadata,
          ...(options.maximumMacOS === undefined ? {} : { maximumMacOS: options.maximumMacOS }),
          sizeBytes: options.sizeBytes ?? metadata.sizeBytes,
        });
  if (state === "available") return Object.freeze({ state, release });
  const notice = Object.freeze({
    noticeId: `notice-${state}-test`,
    releaseId: release.releaseId,
    state,
    reasonCode: state === "paused" ? "verification_review" : "security_review",
    effectiveAt: "2026-08-29T11:00:00.000Z",
  });
  return state === "paused"
    ? Object.freeze({ state, release, notice })
    : Object.freeze({ state, release, notice });
}

describe("release page components", () => {
  it("keeps the prelaunch download action disabled and explains the publication gate", () => {
    render(
      <DownloadExperience
        release={{ state: "prelaunch" }}
        copy={copy()}
        primaryHref="/account/downloads"
        primaryEnabled={false}
        releaseNotesHref="/release-notes"
      />,
    );

    expect(screen.getByText(releaseCtas.available.label).closest("a")).toHaveAttribute(
      "aria-disabled",
      "true",
    );
    expect(
      screen.getByRole("heading", { name: "The Download Boundary Remains Closed" }),
    ).toBeVisible();
    expect(screen.getByText(releaseDownloadCopy.requirementLabel)).toBeVisible();
    expect(screen.queryByRole("figure", { name: "Verified release evidence" })).toBeNull();
    expect(screen.getAllByRole("heading", { level: 1 })).toHaveLength(1);
    expect(screen.getByRole("main")).toHaveAttribute("tabindex", "-1");
    expect(screen.getByRole("main").querySelectorAll("[data-release-dossier='true']")).toHaveLength(
      1,
    );
  });

  it.each([
    [7, "7 bytes"],
    [7_000, "7 KB"],
    [7_000_000, "7 MB"],
    [7_000_000_000, "7 GB"],
  ] as const)("renders all approved evidence for a %i-byte artifact", (sizeBytes, label) => {
    const release = publishedRelease("available", { sizeBytes });
    if (release.state !== "available") throw new Error("Expected an available release fixture");
    render(
      <DownloadExperience
        release={release}
        copy={copy()}
        primaryHref="/account/downloads"
        primaryEnabled
        releaseNotesHref="/release-notes"
        knownLimitationLabels={["Synthetic reviewed limitation"]}
      />,
    );

    expect(screen.getByRole("link", { name: releaseCtas.available.label })).toHaveAttribute(
      "href",
      "/account/downloads",
    );
    expect(screen.getAllByText(new RegExp(label, "u"))).not.toHaveLength(0);
    expect(screen.getByText("Synthetic reviewed limitation")).toBeVisible();
    expect(screen.getByText(/15\.0\.0–27\.0\.0/u)).toBeVisible();
    expect(screen.getByRole("figure", { name: "Verified release evidence" })).toBeVisible();
    expect(screen.getByRole("heading", { name: "Artifact Verification Chain" })).toBeVisible();
    expect(screen.getByText(release.release.evidence.sparkle.appcastSha256)).toBeVisible();
    expect(screen.getByText(release.release.evidence.sparkle.edSignature)).toBeVisible();
    expect(screen.queryByText("limitation-test-only", { exact: true })).toBeNull();
    expect(screen.getAllByRole("heading", { level: 1 })).toHaveLength(1);
    expect(screen.getByRole("main").querySelectorAll("[data-release-dossier='true']")).toHaveLength(
      1,
    );
  });

  it("renders open-ended compatibility and omits an empty limitation list", () => {
    render(
      <DownloadExperience
        release={publishedRelease("available", { maximumMacOS: null })}
        copy={copy()}
        primaryHref="/account/downloads"
        primaryEnabled
        releaseNotesHref="/release-notes"
        knownLimitationLabels={[]}
      />,
    );

    expect(screen.getByText("15.0.0 or later")).toBeVisible();
    expect(screen.queryByRole("heading", { name: "Known Limitations" })).toBeNull();
  });

  it.each([
    ["paused", "release-updates", "Downloads paused for verification", "/download"],
    ["recalled", "security-notice", "Downloads paused for verification", "/security"],
  ] as const)("renders the reviewed %s notice", (state, action, heading, primaryHref) => {
    render(
      <DownloadExperience
        release={publishedRelease(state)}
        copy={copy(action)}
        primaryHref={primaryHref}
        primaryEnabled
        releaseNotesHref="/release-notes"
        reviewedNotice={REVIEWED_NOTICE}
      />,
    );

    expect(screen.getByText(heading)).toBeVisible();
    expect(screen.getByText(REVIEWED_NOTICE.copy.detail)).toBeVisible();
    expect(screen.getByRole("link", { name: copy(action).primaryCta.label })).toHaveAttribute(
      "href",
      primaryHref,
    );
    expect(screen.queryByRole("link", { name: releaseCtas.available.label })).toBeNull();
    expect(screen.getByRole("figure", { name: "Verified release evidence" })).toBeVisible();
    expect(screen.getAllByRole("heading", { level: 1 })).toHaveLength(1);
  });

  it.each(["paused", "recalled"] as const)(
    "does not manufacture an unreviewed %s notice",
    (state) => {
      render(
        <DownloadExperience
          release={publishedRelease(state)}
          copy={copy(state === "paused" ? "release-updates" : "security-notice")}
          primaryHref="/download"
          primaryEnabled={false}
          releaseNotesHref="/release-notes"
        />,
      );

      expect(screen.queryByText(REVIEWED_NOTICE.copy.detail)).toBeNull();
    },
  );

  it("shows a fail-closed degraded notice", () => {
    render(
      <DownloadExperience
        release={{ state: "degraded" }}
        copy={copy()}
        primaryHref="/account/downloads"
        primaryEnabled
        releaseNotesHref="/release-notes"
      />,
    );

    expect(screen.getByText("Release status is temporarily unavailable")).toBeVisible();
  });

  it("renders an empty and populated approved release-note ledger", () => {
    const view = render(<ReleaseNotesIndex entries={[]} downloadHref="/download" />);
    expect(screen.getByText("No Approved Release Notes Yet")).toBeVisible();
    expect(screen.getAllByRole("heading", { level: 1 })).toHaveLength(1);

    view.rerender(<ReleaseNotesIndex entries={releaseNoteEntries} downloadHref="/download" />);
    const entry = releaseNoteEntries[0];
    if (entry === undefined) throw new Error("Synthetic release-note fixture is missing");
    expect(screen.getByRole("link", { name: entry.title })).toHaveAttribute(
      "href",
      `/release-notes/${encodeURIComponent(entry.slug)}`,
    );
    expect(screen.getByText("Unpublished")).toBeVisible();
  });

  it("renders reviewed release-note evidence and rejects an unknown source", () => {
    const entry = releaseNoteEntries[0];
    if (entry === undefined) throw new Error("Synthetic release-note fixture is missing");
    const view = render(
      <ReleaseNoteDetail
        entry={entry}
        evidenceLabels={releaseEvidenceLabels}
        downloadHref="/download"
        indexHref="/release-notes"
      />,
    );
    expect(screen.getByRole("heading", { name: entry.title })).toBeVisible();
    expect(screen.getByRole("navigation", { name: "Release note actions" })).toBeVisible();

    expect(() =>
      view.rerender(
        <ReleaseNoteDetail
          entry={entry}
          evidenceLabels={[]}
          downloadHref="/download"
          indexHref="/release-notes"
        />,
      ),
    ).toThrow(/unknown reviewed evidence/u);
  });
});

describe("release route recovery and loading states", () => {
  it.each([
    [DownloadError, "Release status is temporarily unavailable"],
    [ReleaseNotesError, "Release notes are temporarily unavailable"],
  ] as const)("invokes the reset contract for %s", (ErrorBoundary, title) => {
    const reset = vi.fn<() => void>();
    render(<ErrorBoundary reset={reset} />);
    fireEvent.click(screen.getByRole("button", { name: "Try again" }));
    expect(screen.getByText(title)).toBeVisible();
    expect(reset).toHaveBeenCalledOnce();
  });

  it.each([
    [DownloadLoading, "Loading release status"],
    [ReleaseNotesLoading, "Loading release notes"],
  ] as const)("announces %s without exposing content", (LoadingState, label) => {
    render(<LoadingState />);
    expect(screen.getByRole("main", { name: label })).toHaveAttribute("aria-busy", "true");
  });
});
