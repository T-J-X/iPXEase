import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { once } from "node:events";
import { fileURLToPath } from "node:url";
import { test } from "node:test";

const serverPath = fileURLToPath(new URL("../fixtures/site/server.mjs", import.meta.url));

async function startServer() {
  const child = spawn(process.execPath, [serverPath], {
    env: { ...process.env, PORT: "0" },
    stdio: ["ignore", "pipe", "pipe"],
  });

  const baseUrl = await new Promise((resolve, reject) => {
    const timeout = setTimeout(() => {
      child.kill("SIGTERM");
      reject(new Error("Fixture server did not become ready."));
    }, 5_000);
    const fail = (error) => {
      clearTimeout(timeout);
      reject(error);
    };
    child.once("error", fail);
    child.once("exit", (code) =>
      fail(new Error(`Fixture server exited before readiness (${code}).`)),
    );
    child.stdout.on("data", (chunk) => {
      const match = /ready at (http:\/\/127\.0\.0\.1:\d+)/.exec(String(chunk));
      if (!match) return;
      clearTimeout(timeout);
      resolve(match[1]);
    });
  });

  return { baseUrl, child };
}

void test("fixture server exposes real health, 404, and safe-error statuses", async () => {
  const { baseUrl, child } = await startServer();
  try {
    const health = await fetch(`${baseUrl}/__quality__/health`);
    const missing = await fetch(`${baseUrl}/this-route-must-never-exist-w06`);
    const error = await fetch(`${baseUrl}/__quality__/global-error`);

    assert.equal(health.status, 204);
    assert.equal(missing.status, 404);
    assert.match(await missing.text(), /No boot route for this address/);
    assert.equal(error.status, 500);
    assert.doesNotMatch(await error.text(), /stack|exception|database|token/i);
  } finally {
    if (child.exitCode === null) {
      const exited = once(child, "exit");
      child.kill("SIGTERM");
      await exited;
    }
  }
});
