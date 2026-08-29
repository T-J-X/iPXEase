import { spawn } from "node:child_process";
import { mkdir } from "node:fs/promises";
import net from "node:net";
import path from "node:path";
import { setTimeout as delay } from "node:timers/promises";

import { chromium } from "@playwright/test";

function reservePort() {
  return new Promise((resolve, reject) => {
    const server = net.createServer();
    server.unref();
    server.once("error", reject);
    server.listen(0, "127.0.0.1", () => {
      const address = server.address();

      if (!address || typeof address === "string") {
        reject(new Error("Could not reserve a local port."));
        return;
      }

      const { port } = address;
      server.close((error) => (error ? reject(error) : resolve(port)));
    });
  });
}

async function waitForServer(url, processOutput) {
  for (let attempt = 0; attempt < 80; attempt += 1) {
    try {
      const response = await fetch(url, { redirect: "manual" });

      if (response.status < 500) {
        return;
      }
    } catch {
      // The server is still starting.
    }

    await delay(250);
  }

  throw new Error(`Next.js did not become ready.\n${processOutput.join("")}`);
}

const port = await reservePort();
const origin = `http://127.0.0.1:${port}`;
const nextCli = path.resolve(process.cwd(), "node_modules/next/dist/bin/next");
const artifactsDirectory = path.resolve(process.cwd(), ".artifacts");
const processOutput = [];

await mkdir(artifactsDirectory, { recursive: true });

const server = spawn(
  process.execPath,
  [nextCli, "start", "--hostname", "127.0.0.1", "--port", String(port)],
  {
    cwd: process.cwd(),
    env: {
      ...process.env,
      IPXEASE_ENABLE_FOUNDATION_SMOKE: "true",
      IPXEASE_VENDOR_MODE: "fake",
      NEXT_TELEMETRY_DISABLED: "1",
    },
    stdio: ["ignore", "pipe", "pipe"],
  },
);

server.stdout.on("data", (chunk) => processOutput.push(chunk.toString()));
server.stderr.on("data", (chunk) => processOutput.push(chunk.toString()));

let browser;

try {
  await waitForServer(`${origin}/foundation-smoke`, processOutput);
  browser = await chromium.launch();
  const page = await browser.newPage();

  for (const viewport of [
    { width: 320, height: 800 },
    { width: 1440, height: 900 },
  ]) {
    await page.setViewportSize(viewport);
    const response = await page.goto(`${origin}/foundation-smoke`, { waitUntil: "networkidle" });

    if (response?.status() !== 200) {
      throw new Error(`Foundation smoke returned ${response?.status() ?? "no response"}.`);
    }

    const overflow = await page.evaluate(() => ({
      body: document.body.scrollWidth - document.body.clientWidth,
      document: document.documentElement.scrollWidth - document.documentElement.clientWidth,
    }));

    if (overflow.body > 0 || overflow.document > 0) {
      throw new Error(`Horizontal overflow at ${viewport.width}px: ${JSON.stringify(overflow)}.`);
    }

    await page.screenshot({
      fullPage: true,
      path: path.join(artifactsDirectory, `foundation-smoke-${viewport.width}.png`),
    });
  }

  const notFoundResponse = await page.goto(`${origin}/w01-framework-default-not-found`, {
    waitUntil: "networkidle",
  });

  if (notFoundResponse?.status() !== 404) {
    throw new Error(
      `Framework default not-found returned ${notFoundResponse?.status() ?? "no response"}.`,
    );
  }

  console.log(
    "Browser smoke passed at 320px and 1440px; framework default not-found returned 404.",
  );
} finally {
  await browser?.close();
  server.kill("SIGTERM");
}
