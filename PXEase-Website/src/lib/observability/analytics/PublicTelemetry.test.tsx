// @vitest-environment jsdom

import { render } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";

interface TelemetryEvent {
  readonly route?: string;
  readonly url: string;
}

interface AnalyticsProps {
  readonly beforeSend: (event: TelemetryEvent) => TelemetryEvent | null;
  readonly debug: boolean;
}

interface SpeedInsightsProps extends AnalyticsProps {
  readonly sampleRate: number;
}

const mocks = vi.hoisted(() => ({
  analytics: vi.fn<(props: AnalyticsProps) => null>(() => null),
  pathname: vi.fn<() => string>(() => "/pricing"),
  speedInsights: vi.fn<(props: SpeedInsightsProps) => null>(() => null),
}));

vi.mock("next/navigation", () => ({ usePathname: mocks.pathname }));
vi.mock("@vercel/analytics/next", () => ({ Analytics: mocks.analytics }));
vi.mock("@vercel/speed-insights/next", () => ({
  SpeedInsights: mocks.speedInsights,
}));

import { PublicTelemetry } from "./PublicTelemetry";

describe("public telemetry mounting", () => {
  beforeEach(() => {
    mocks.analytics.mockClear();
    mocks.pathname.mockReset();
    mocks.pathname.mockReturnValue("/pricing");
    mocks.speedInsights.mockClear();
  });

  it("stays unmounted without approval and on sensitive routes", () => {
    const view = render(<PublicTelemetry />);
    expect(mocks.analytics).not.toHaveBeenCalled();
    expect(mocks.speedInsights).not.toHaveBeenCalled();

    mocks.pathname.mockReturnValue("/support/contact");
    view.rerender(<PublicTelemetry enabled />);
    expect(mocks.analytics).not.toHaveBeenCalled();
    expect(mocks.speedInsights).not.toHaveBeenCalled();
  });

  it("mounts both vendors with low-cardinality same-origin filters", () => {
    mocks.pathname.mockReturnValue("/release-notes/2.4.1");
    render(<PublicTelemetry enabled />);

    const analyticsProps = mocks.analytics.mock.calls[0]?.[0];
    const speedInsightsProps = mocks.speedInsights.mock.calls[0]?.[0];
    expect(analyticsProps?.debug).toBe(false);
    expect(speedInsightsProps).toMatchObject({ debug: false, sampleRate: 0.1 });

    const event = {
      route: "/release-notes/2.4.1",
      url: `${window.location.origin}/release-notes/2.4.1?email=private@example.com`,
    };
    const expected = {
      route: "/release-notes/[slug]",
      url: `${window.location.origin}/release-notes/[slug]`,
    };
    expect(analyticsProps?.beforeSend(event)).toEqual(expected);
    expect(speedInsightsProps?.beforeSend(event)).toEqual(expected);
    expect(
      analyticsProps?.beforeSend({
        url: "https://unexpected.example/product",
      }),
    ).toBeNull();
  });
});
