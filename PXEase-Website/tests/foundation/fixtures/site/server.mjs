import { createServer } from "node:http";

const host = "127.0.0.1";
const port = Number.parseInt(process.env.PORT ?? "4173", 10);

function pageDocument({ status = 200, failure = "", title = "IPXEase quality fixture" } = {}) {
  const axeFailure = failure === "axe" ? '<button type="button"></button>' : "";
  const overflowFailure =
    failure === "overflow" ? '<div role="alert" style="width:200vw">Overflow proof</div>' : "";

  return `<!doctype html>
<html lang="en-GB">
  <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <meta name="description" content="Synthetic, credential-free IPXEase quality harness fixture.">
    <meta name="robots" content="noindex,nofollow">
    <title>${title}</title>
    <style>
      :root { color-scheme: light dark; font-family: system-ui, sans-serif; }
      * { box-sizing: border-box; }
      html, body { margin: 0; max-width: 100%; overflow-x: clip; }
      body { min-height: 100vh; background: Canvas; color: CanvasText; }
      a, button, input { min-height: 44px; font: inherit; }
      a:focus-visible, button:focus-visible, input:focus-visible { outline: 3px solid LinkText; outline-offset: 3px; }
      .skip-link { position: absolute; inset-block-start: -5rem; inset-inline-start: 1rem; padding: .75rem; background: Canvas; color: CanvasText; z-index: 10; }
      .skip-link:focus { inset-block-start: 1rem; }
      header, main, footer { width: min(100% - 2rem, 72rem); margin-inline: auto; }
      header { padding-block: 1rem; }
      nav ul { display: flex; flex-wrap: wrap; gap: 1rem; padding: 0; list-style: none; }
      main { padding-block: clamp(2rem, 8vw, 7rem); }
      h1 { max-width: 16ch; font-size: clamp(2rem, 8vw, 5rem); line-height: 1; overflow-wrap: anywhere; }
      p { max-width: 68ch; line-height: 1.6; }
      .signal { width: min(100%, 36rem); aspect-ratio: 16 / 5; border: 2px solid currentColor; background: linear-gradient(90deg, transparent, color-mix(in srgb, currentColor 18%, transparent), transparent); animation: pulse 2s ease-in-out infinite; }
      @keyframes pulse { 50% { opacity: .55; } }
      @media (prefers-reduced-motion: reduce) { .signal { animation: none; } }
      footer { padding-block: 2rem; }
    </style>
  </head>
  <body data-status="${status}">
    <a class="skip-link" href="#main">Skip to main content</a>
    <header>
      <nav aria-label="Main">
        <ul><li><a href="/">Home</a></li><li><a href="/__quality__/not-found">Status probe</a></li></ul>
      </nav>
    </header>
    <main id="main" tabindex="-1">
      <p><strong>Test-only fixture</strong></p>
      <h1>${title}</h1>
      <p>This static page proves the cross-browser harness without standing in for a product route.</p>
      <div class="signal" role="img" aria-label="Static packet signal test pattern"></div>
      <p><button type="button">Run synthetic check</button></p>
      <label for="synthetic-email">Synthetic email</label>
      <input id="synthetic-email" type="email" autocomplete="email" value="customer@test.invalid">
      ${axeFailure}
      ${overflowFailure}
    </main>
    <footer><a href="/support">Support fixture link</a></footer>
  </body>
</html>`;
}

async function handleRequest(request, response) {
  const url = new URL(request.url ?? "/", `http://${host}:${port}`);

  if (url.pathname === "/__quality__/health") {
    response.writeHead(204, { "cache-control": "no-store" });
    response.end();
    return;
  }

  const failure = url.searchParams.get("failure") ?? "";
  if (failure === "performance") {
    await new Promise((resolve) => setTimeout(resolve, 3_000));
  }

  const status = ["/__quality__/not-found", "/this-route-must-never-exist-w06"].includes(
    url.pathname,
  )
    ? 404
    : url.pathname === "/__quality__/global-error"
      ? 500
      : 200;
  const title =
    status === 404
      ? "No boot route for this address"
      : status === 500
        ? "Safe global error"
        : "IPXEase quality fixture";

  response.writeHead(status, {
    "cache-control": "no-store",
    "content-type": "text/html; charset=utf-8",
    "x-content-type-options": "nosniff",
  });
  response.end(pageDocument({ status, failure, title }));
}

const server = createServer((request, response) => {
  void handleRequest(request, response).catch(() => {
    if (response.headersSent) {
      response.destroy();
      return;
    }

    response.writeHead(500, {
      "cache-control": "no-store",
      "content-type": "text/plain; charset=utf-8",
      "x-content-type-options": "nosniff",
    });
    response.end("Safe fixture error");
  });
});

server.listen(port, host, () => {
  const address = server.address();
  const activePort = typeof address === "object" && address ? address.port : port;
  process.stdout.write(`IPXEase quality fixture ready at http://${host}:${activePort}\n`);
});

for (const signal of ["SIGINT", "SIGTERM"]) {
  process.on(signal, () => {
    server.close(() => process.exit(0));
  });
}
