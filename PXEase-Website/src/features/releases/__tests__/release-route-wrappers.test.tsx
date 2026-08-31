// @vitest-environment jsdom

import { render, screen } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";

import type { ReleaseNoteEntry } from "@/content/releases";

import type { PublicReleaseDTO } from "../public/current-release";

const mocks = vi.hoisted(() => ({
  getCurrentRelease: vi.fn<() => Promise<PublicReleaseDTO>>(),
  getCurrentReleasePresentation: vi.fn<() => unknown>(),
  getReleaseNoteByVersion: vi.fn<(version: string) => ReleaseNoteEntry | null>(),
  getReviewedReleaseLimitation: vi.fn<(limitationId: string) => { copy: string } | null>(),
  handleConfiguredArtifactDownload:
    vi.fn<(request: Request, releaseId: string) => Promise<Response>>(),
  handleConfiguredDownloadIssuance: vi.fn<(request: Request) => Promise<Response>>(),
  listReleaseNotes: vi.fn<() => ReleaseNoteEntry[]>(),
  notFound: vi.fn<() => never>(),
  verifyReleaseStateNotice: vi.fn<(reference: unknown) => unknown>(),
}));

vi.mock("server-only", () => ({}));
vi.mock("next/navigation", () => ({ notFound: mocks.notFound }));
vi.mock("@/features/releases/public/get-current-release", () => ({
  getCurrentRelease: mocks.getCurrentRelease,
}));
vi.mock("@/features/releases/server/configured-download-handlers", () => ({
  handleConfiguredArtifactDownload: mocks.handleConfiguredArtifactDownload,
  handleConfiguredDownloadIssuance: mocks.handleConfiguredDownloadIssuance,
}));
vi.mock("@/content/releases", async (importOriginal) => {
  const actual = await importOriginal<typeof import("@/content/releases")>();
  return {
    ...actual,
    getCurrentReleasePresentation: mocks.getCurrentReleasePresentation,
    getReleaseNoteByVersion: mocks.getReleaseNoteByVersion,
    getReviewedReleaseLimitation: mocks.getReviewedReleaseLimitation,
    listReleaseNotes: mocks.listReleaseNotes,
    verifyReleaseStateNotice: mocks.verifyReleaseStateNotice,
  };
});

import {
  releaseCtas,
  releaseDownloadCopy,
  releaseNoteEntries,
  releaseSeoMetadata,
} from "@/content/releases";
import {
  GET as getPublicRelease,
  HEAD as headPublicRelease,
} from "../../../app/api/public/releases/current/route";
import {
  GET as getArtifact,
  HEAD as headArtifact,
} from "../../../app/api/releases/artifacts/[releaseId]/route";
import { POST as issueDownload } from "../../../app/api/releases/downloads/route";
import DownloadPage, {
  generateMetadata as generateDownloadMetadata,
} from "../../../app/download/page";
import ReleaseNotePage, {
  dynamicParams,
  generateMetadata as generateReleaseNoteMetadata,
  generateStaticParams,
} from "../../../app/release-notes/[version]/page";
import ReleaseNotesPage, {
  metadata as releaseNotesMetadata,
} from "../../../app/release-notes/page";
import { createAvailableReleaseFixture } from "../__fixtures__/release-fixtures";
import { toPublicReleaseMetadata } from "../public/current-release";

const NOTICE = Object.freeze({
  copy: Object.freeze({
    eyebrow: "Release review",
    heading: "Reviewed release notice",
    summary: "New downloads are paused.",
    detail: "The immutable artifact is under review.",
    nextAction: "Check again later.",
  }),
  seo: Object.freeze({
    title: "Reviewed IPXEase release notice",
    description: "An approved release status notice.",
    index: false,
  }),
});

function availableRelease(): PublicReleaseDTO {
  return Object.freeze({
    state: "available",
    release: toPublicReleaseMetadata(createAvailableReleaseFixture()),
  });
}

function statefulRelease(state: "paused" | "recalled"): PublicReleaseDTO {
  const available = availableRelease();
  if (available.state !== "available") throw new Error("Synthetic release is unavailable");
  return Object.freeze({
    state,
    release: available.release,
    notice: Object.freeze({
      noticeId: `notice-${state}-test`,
      releaseId: available.release.releaseId,
      state,
      reasonCode: state === "paused" ? "verification_review" : "security_review",
      effectiveAt: "2026-08-29T11:00:00.000Z",
    }),
  });
}

function requestWithUrl(url: string, method: "GET" | "HEAD" = "GET"): Request {
  const request = new Request("https://www.ipxease.test/api/public/releases/current", { method });
  Object.defineProperty(request, "url", { configurable: true, value: url });
  return request;
}

beforeEach(() => {
  vi.clearAllMocks();
  mocks.getCurrentRelease.mockResolvedValue(Object.freeze({ state: "prelaunch" }));
  mocks.getCurrentReleasePresentation.mockReturnValue({
    state: "prelaunch",
    statusLabel: releaseDownloadCopy.statusLabel,
    headline: releaseDownloadCopy.headline,
    summary: releaseDownloadCopy.summary,
    cta: releaseCtas.prelaunch,
    ctaEnabled: false,
    ctaOperationalStatus: "pending-double-opt-in-integration",
    downloadAvailable: false,
    approvedRelease: null,
    claimIds: ["claim-release-prelaunch"],
  });
  mocks.getReleaseNoteByVersion.mockReturnValue(null);
  mocks.getReviewedReleaseLimitation.mockReturnValue(null);
  mocks.listReleaseNotes.mockReturnValue([]);
  mocks.notFound.mockImplementation(() => {
    throw new Error("not-found");
  });
  mocks.verifyReleaseStateNotice.mockReturnValue({ notice: NOTICE });
});

describe("public release API wrapper", () => {
  it("returns a public credential-free state with explicit cache and robot policy", async () => {
    const response = await getPublicRelease(
      new Request("https://www.ipxease.test/api/public/releases/current"),
    );

    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toEqual({ state: "prelaunch" });
    expect(response.headers.get("cache-control")).toContain("must-revalidate");
    expect(response.headers.get("referrer-policy")).toBe("no-referrer");
    expect(response.headers.get("x-robots-tag")).toContain("noindex");
  });

  it.each([
    "https://www.ipxease.test/api/public/releases/current?releaseId=synthetic",
    "https://user:password@www.ipxease.test/api/public/releases/current",
    "not a valid absolute URL",
  ])("rejects ambient request data in %s", async (url) => {
    const response = await getPublicRelease(requestWithUrl(url));
    expect(response.status).toBe(400);
    await expect(response.json()).resolves.toEqual({ state: "degraded" });
    expect(response.headers.get("cache-control")).toContain("private, no-store");
  });

  it("maps a failed or degraded catalogue query to a private 503", async () => {
    mocks.getCurrentRelease.mockRejectedValueOnce(new Error("synthetic catalogue outage"));
    const failed = await getPublicRelease(
      new Request("https://www.ipxease.test/api/public/releases/current"),
    );
    expect(failed.status).toBe(503);
    await expect(failed.json()).resolves.toEqual({ state: "degraded" });

    mocks.getCurrentRelease.mockResolvedValueOnce(Object.freeze({ state: "degraded" }));
    const degraded = await getPublicRelease(
      new Request("https://www.ipxease.test/api/public/releases/current"),
    );
    expect(degraded.status).toBe(503);
  });

  it("serves HEAD with the same validation and no body", async () => {
    const response = await headPublicRelease(
      new Request("https://www.ipxease.test/api/public/releases/current", { method: "HEAD" }),
    );
    expect(response.status).toBe(200);
    expect(await response.text()).toBe("");

    const rejected = await headPublicRelease(requestWithUrl("invalid", "HEAD"));
    expect(rejected.status).toBe(400);
    expect(await rejected.text()).toBe("");
  });
});

describe("protected release API wrappers", () => {
  it.each([
    [getArtifact, "GET"],
    [headArtifact, "HEAD"],
  ] as const)("delegates %s with the resolved opaque release ID", async (handler, method) => {
    mocks.handleConfiguredArtifactDownload.mockResolvedValueOnce(
      new Response(null, { status: method === "HEAD" ? 200 : 206 }),
    );
    const request = new Request("https://www.ipxease.test/api/releases/artifacts/release-test-1", {
      method,
    });
    const response = await handler(request, {
      params: Promise.resolve({ releaseId: "release-test-1" }),
    });
    expect(response.status).toBe(method === "HEAD" ? 200 : 206);
    expect(mocks.handleConfiguredArtifactDownload).toHaveBeenCalledWith(request, "release-test-1");
  });

  it("delegates issuance without adding client authority", async () => {
    mocks.handleConfiguredDownloadIssuance.mockResolvedValueOnce(
      Response.json({ state: "degraded" }, { status: 503 }),
    );
    const request = new Request("https://www.ipxease.test/api/releases/downloads", {
      method: "POST",
    });
    expect((await issueDownload(request)).status).toBe(503);
    expect(mocks.handleConfiguredDownloadIssuance).toHaveBeenCalledWith(request);
  });
});

describe("download page wrapper", () => {
  it("uses absolute canonical metadata and noindex for degraded state", async () => {
    mocks.getCurrentRelease.mockResolvedValueOnce(Object.freeze({ state: "degraded" }));
    const metadata = await generateDownloadMetadata();
    expect(metadata.alternates?.canonical).toMatch(/^https:\/\//u);
    expect(metadata.robots).toEqual({ index: false, follow: false });
  });

  it.each(["paused", "recalled"] as const)("uses only reviewed %s metadata", async (state) => {
    mocks.getCurrentRelease.mockResolvedValueOnce(statefulRelease(state));
    const metadata = await generateDownloadMetadata();
    expect(metadata.title).toBe(NOTICE.seo.title);
    expect(metadata.robots).toEqual({ index: false, follow: false });
  });

  it("falls back to noindex base metadata when a state notice is not verified", async () => {
    mocks.getCurrentRelease.mockResolvedValueOnce(statefulRelease("paused"));
    mocks.verifyReleaseStateNotice.mockImplementationOnce(() => {
      throw new Error("synthetic notice mismatch");
    });
    const metadata = await generateDownloadMetadata();
    expect(metadata.title).toBe(releaseSeoMetadata.download.title);
    expect(metadata.robots).toEqual({ index: false, follow: false });
  });

  it("renders approved evidence and only reviewed known limitations", async () => {
    mocks.getCurrentRelease.mockResolvedValueOnce(availableRelease());
    mocks.getReviewedReleaseLimitation
      .mockReturnValueOnce({ copy: "Reviewed limitation copy" })
      .mockReturnValueOnce(null);
    render(await DownloadPage());
    expect(screen.getByRole("heading", { name: "Verified release evidence" })).toBeVisible();
    expect(screen.getByText("Reviewed limitation copy")).toBeVisible();
  });

  it("renders a reviewed state notice and degrades on notice mismatch", async () => {
    mocks.getCurrentRelease.mockResolvedValueOnce(statefulRelease("recalled"));
    const view = render(await DownloadPage());
    expect(screen.getByText(NOTICE.copy.heading)).toBeVisible();
    view.unmount();

    mocks.getCurrentRelease.mockResolvedValueOnce(statefulRelease("paused"));
    mocks.verifyReleaseStateNotice.mockImplementationOnce(() => {
      throw new Error("synthetic notice mismatch");
    });
    render(await DownloadPage());
    expect(screen.getByText("Release status is temporarily unavailable")).toBeVisible();
  });

  it("keeps the current prelaunch CTA disabled", async () => {
    render(await DownloadPage());
    expect(screen.getByText(releaseCtas.prelaunch.label)).toHaveAttribute("aria-disabled", "true");
  });
});

describe("release-note route wrappers", () => {
  it("keeps dynamicParams disabled and emits only approved static entries", () => {
    mocks.listReleaseNotes.mockReturnValueOnce(releaseNoteEntries);
    expect(dynamicParams).toBe(false);
    expect(generateStaticParams()).toEqual(
      releaseNoteEntries.map((entry) => ({ version: entry.slug })),
    );
  });

  it("uses an absolute canonical for an approved note", async () => {
    const entry = releaseNoteEntries[0];
    if (entry === undefined) throw new Error("Synthetic release-note fixture is missing");
    mocks.getReleaseNoteByVersion.mockReturnValue(entry);
    const metadata = await generateReleaseNoteMetadata({
      params: Promise.resolve({ version: entry.slug }),
    });
    expect(metadata.title).toBe(entry.seo.title);
    expect(metadata.alternates?.canonical).toMatch(/^https:\/\//u);
    expect(metadata.robots).toEqual({ index: entry.seo.index, follow: entry.seo.index });

    render(await ReleaseNotePage({ params: Promise.resolve({ version: entry.slug }) }));
    expect(screen.getByRole("heading", { name: entry.title })).toBeVisible();
  });

  it("invokes the real not-found boundary for unknown metadata and pages", async () => {
    await expect(
      generateReleaseNoteMetadata({ params: Promise.resolve({ version: "unknown" }) }),
    ).rejects.toThrow("not-found");
    await expect(
      ReleaseNotePage({ params: Promise.resolve({ version: "unknown" }) }),
    ).rejects.toThrow("not-found");
    expect(mocks.notFound).toHaveBeenCalledTimes(2);
  });

  it("renders the approved index and exposes an absolute index canonical", () => {
    mocks.listReleaseNotes.mockReturnValueOnce(releaseNoteEntries);
    render(<ReleaseNotesPage />);
    expect(screen.getByRole("heading", { name: "Release notes" })).toBeVisible();
    expect(releaseNotesMetadata.alternates?.canonical).toMatch(/^https:\/\//u);
  });
});
