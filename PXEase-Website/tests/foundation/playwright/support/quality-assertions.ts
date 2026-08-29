import { expect, type APIRequestContext, type Page } from "@playwright/test";

export async function assertNoHorizontalOverflow(page: Page): Promise<void> {
  const dimensions = await page.evaluate(() => ({
    clientWidth: document.documentElement.clientWidth,
    scrollWidth: document.documentElement.scrollWidth,
    offenders: [
      ...document.body.querySelectorAll<HTMLElement>(
        "a, button, input, select, textarea, [role], h1, h2, h3, h4, h5, h6, p, li, img, video",
      ),
    ]
      .filter((element) => {
        const bounds = element.getBoundingClientRect();
        const style = getComputedStyle(element);
        return (
          style.display !== "none" &&
          style.visibility !== "hidden" &&
          bounds.width > 0 &&
          (bounds.left < -1 || bounds.right > document.documentElement.clientWidth + 1)
        );
      })
      .slice(0, 5)
      .map(
        (element) =>
          `${element.tagName.toLowerCase()}${element.id ? `#${element.id}` : ""}${
            element.className ? `.${element.className.trim().replaceAll(/\s+/g, ".")}` : ""
          }`,
      ),
  }));

  expect(
    dimensions.scrollWidth,
    `scrollWidth ${dimensions.scrollWidth} exceeds clientWidth ${dimensions.clientWidth}`,
  ).toBeLessThanOrEqual(dimensions.clientWidth + 1);
  expect(
    dimensions.offenders,
    `Elements escape the viewport: ${dimensions.offenders.join(", ")}`,
  ).toEqual([]);
}

export async function applyTextOnlyZoom(page: Page, percentage: 200 | 400): Promise<void> {
  await page.addStyleTag({
    content: `html { font-size: ${percentage}% !important; }`,
  });
}

export async function assertFocusedElementVisible(page: Page): Promise<void> {
  const state = await page.evaluate(() => {
    const element = document.activeElement;
    if (!(element instanceof HTMLElement)) {
      return { visible: false, reason: "No HTMLElement is focused" };
    }

    const bounds = element.getBoundingClientRect();
    const style = getComputedStyle(element);
    const hasFocusIndicator =
      (style.outlineStyle !== "none" && Number.parseFloat(style.outlineWidth) > 0) ||
      style.boxShadow !== "none";
    const visible =
      bounds.width > 0 &&
      bounds.height > 0 &&
      bounds.bottom > 0 &&
      bounds.right > 0 &&
      bounds.top < innerHeight &&
      bounds.left < innerWidth &&
      style.visibility !== "hidden" &&
      style.display !== "none";

    return {
      visible: visible && hasFocusIndicator,
      reason: !visible
        ? `${element.tagName} is outside or hidden`
        : hasFocusIndicator
          ? ""
          : `${element.tagName} has no computed outline or box-shadow focus indicator`,
    };
  });

  expect(state.visible, state.reason).toBe(true);
}

export async function assertHttpStatus(
  request: APIRequestContext,
  path: string,
  expectedStatus: number,
): Promise<void> {
  const response = await request.get(path, { failOnStatusCode: false });
  expect(response.status(), `${path} must return a real ${expectedStatus} response`).toBe(
    expectedStatus,
  );
}
