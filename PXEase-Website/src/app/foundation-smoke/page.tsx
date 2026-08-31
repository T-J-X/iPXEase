import type { Metadata } from "next";
import { notFound } from "next/navigation";

import { env } from "@/env";
import { resolveFoundationRuntimeMode } from "@/foundation/vendor-mode";

export const dynamic = "force-dynamic";

export const metadata: Metadata = {
  robots: {
    follow: false,
    index: false,
  },
  title: "Foundation smoke",
};

export default function FoundationSmokePage() {
  if (!env.IPXEASE_ENABLE_FOUNDATION_SMOKE) {
    notFound();
  }

  const runtime = resolveFoundationRuntimeMode(env.IPXEASE_VENDOR_MODE);

  return (
    <main className="foundation-smoke" id="main-content" tabIndex={-1}>
      <section aria-labelledby="foundation-smoke-title" className="foundation-smoke__panel">
        <p className="foundation-smoke__eyebrow">Private verification surface</p>
        <h1 id="foundation-smoke-title">IPXEase foundation</h1>
        <p className="foundation-smoke__summary">
          This environment-gated route verifies the server-rendered application shell without
          standing in for a product or marketing page.
        </p>
        <dl>
          <dt>Rendering</dt>
          <dd>React Server Component</dd>
          <dt>Vendor mode</dt>
          <dd>{runtime.mode}</dd>
          <dt>Fake gateways</dt>
          <dd>{runtime.usesFakeGateways ? "enabled" : "disabled"}</dd>
        </dl>
      </section>
    </main>
  );
}
