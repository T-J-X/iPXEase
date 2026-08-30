import assert from "node:assert/strict";
import { describe, expect, test } from "vitest";

import robots from "@/app/robots";
import { robotsSource } from "@/content/seo";

const LIVE_BASE_URL = process.env.IPXEASE_LIVE_BASE_URL;

describe("robots metadata route", () => {
  test("publishes only the reviewed origin-free crawl policy", () => {
    const policy = robots();

    expect(policy).toEqual({
      rules: {
        allow: robotsSource.allow,
        disallow: robotsSource.disallow,
        userAgent: robotsSource.userAgent,
      },
    });
    expect(policy).not.toHaveProperty("host");
    expect(policy).not.toHaveProperty("sitemap");
    expect(JSON.stringify(policy)).not.toMatch(/https?:\/\//u);
  });
});

describe.skipIf(LIVE_BASE_URL === undefined)("clean-built robots route", () => {
  test("serves the reviewed exclusions without an unapproved origin", async () => {
    assert.ok(LIVE_BASE_URL);
    const response = await fetch(new URL("/robots.txt", LIVE_BASE_URL));
    const body = await response.text();
    const lines = body
      .split(/\r?\n/u)
      .map((line) => line.trim())
      .filter(Boolean);

    assert.equal(response.status, 200);
    assert.match(response.headers.get("content-type") ?? "", /^text\/plain\b/u);
    assert.equal(
      lines.filter((line) => line === `User-Agent: ${robotsSource.userAgent}`).length,
      1,
    );
    assert.equal(lines.filter((line) => line === `Allow: ${robotsSource.allow[0]}`).length, 1);
    for (const path of robotsSource.disallow) {
      assert.equal(lines.filter((line) => line === `Disallow: ${path}`).length, 1, path);
    }
    assert.equal(
      lines.some((line) => /^(?:Host|Sitemap):/iu.test(line)),
      false,
    );
    assert.equal(/https?:\/\//u.test(body), false);
  });
});
