// @vitest-environment jsdom

import { cleanup, render, screen } from "@testing-library/react";
import { afterEach, describe, expect, it } from "vitest";

import { ProgressState } from "../ProgressState";

afterEach(cleanup);

describe("ProgressState", () => {
  it("normalises invalid numeric input before it reaches the native control", () => {
    render(
      <ProgressState
        kind="determinate"
        label="Preparing release"
        max={Number.POSITIVE_INFINITY}
        value={Number.NaN}
      />,
    );

    const progress = screen.getByRole("progressbar", {
      name: "Preparing release",
    });

    expect(progress.getAttribute("max")).toBe("100");
    expect(progress.getAttribute("value")).toBe("0");
    expect(progress.getAttribute("aria-valuetext")).toBe("0%");
  });
});
