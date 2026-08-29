const { test, chromium } = require("@playwright/test");

test("capture Patriot Dreams scroll states", async () => {
  const browser = await chromium.launch({ channel: "chrome" });
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  await page.goto("https://www.bolderapps.com/projects/patriot-dreams", {
    waitUntil: "networkidle",
  });
  const height = await page.evaluate(() => document.documentElement.scrollHeight);
  const stops = Array.from(
    new Set(
      Array.from({ length: Math.ceil(height / 850) }, (_, index) =>
        Math.min(index * 850, height - 900),
      ),
    ),
  );
  for (let index = 0; index < stops.length; index += 1) {
    await page.evaluate((y) => window.scrollTo({ top: y, behavior: "instant" }), stops[index]);
    await page.waitForTimeout(650);
    await page.screenshot({ path: `/tmp/patriot-scroll-${String(index).padStart(2, "0")}.png` });
  }
  console.log(JSON.stringify({ height, stops }));
  await browser.close();
});
