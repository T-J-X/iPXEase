// @vitest-environment node

import { readFileSync, readdirSync, statSync } from "node:fs";
import { fileURLToPath } from "node:url";

import { describe, expect, it } from "vitest";

import { publicTokenVariables } from "../../../styles/tokens";

const uiRoot = fileURLToPath(new URL("..", import.meta.url));
const appRoot = fileURLToPath(new URL("../../../app/", import.meta.url));
const stylesRoot = fileURLToPath(new URL("../../../styles/", import.meta.url));

function filesBelow(root: string, extension: RegExp): string[] {
  return readdirSync(root, { withFileTypes: true }).flatMap((entry) => {
    const path = `${root}/${entry.name}`;

    if (entry.isDirectory()) {
      return entry.name === "__tests__" ? [] : filesBelow(path, extension);
    }

    return extension.test(entry.name) ? [path] : [];
  });
}

function declarationMap(block: string) {
  return new Map<string, string>(
    [...block.matchAll(/(--[a-z0-9-]+):\s*([^;]+);/g)].flatMap((match) => {
      const name = match[1];
      const value = match[2];

      return name && value ? [[name, value.trim()] as const] : [];
    }),
  );
}

function selectorBlock(source: string, pattern: RegExp) {
  const match = source.match(pattern);

  if (!match?.[1]) {
    throw new Error(`Token selector did not match ${pattern.source}`);
  }

  return match[1];
}

function resolveHex(name: string, variables: Map<string, string>): string {
  const value = variables.get(name);

  if (!value) {
    throw new Error(`Missing colour token ${name}`);
  }

  const reference = value.match(/^var\((--[a-z0-9-]+)\)$/)?.[1];

  if (reference) {
    return resolveHex(reference, variables);
  }

  if (!/^#[0-9a-f]{6}$/i.test(value)) {
    throw new Error(`Expected a six-digit hex value for ${name}, received ${value}`);
  }

  return value;
}

function relativeLuminance(hex: string) {
  const channels = hex
    .slice(1)
    .match(/.{2}/g)
    ?.map((channel) => Number.parseInt(channel, 16) / 255)
    .map((channel) => (channel <= 0.04045 ? channel / 12.92 : ((channel + 0.055) / 1.055) ** 2.4));

  const [red, green, blue] = channels ?? [];

  if (red === undefined || green === undefined || blue === undefined) {
    throw new Error(`Could not calculate luminance for ${hex}`);
  }

  return 0.2126 * red + 0.7152 * green + 0.0722 * blue;
}

function contrastRatio(foreground: string, background: string) {
  const [lighter, darker] = [relativeLuminance(foreground), relativeLuminance(background)].toSorted(
    (a, b) => b - a,
  );

  if (lighter === undefined || darker === undefined) {
    throw new Error("Could not order colour luminance values");
  }

  return (lighter + 0.05) / (darker + 0.05);
}

describe("primitive source boundaries", () => {
  it("does not import animation, auth, commerce, or licensing SDKs", () => {
    const source = filesBelow(uiRoot, /\.(?:ts|tsx)$/)
      .map((path) => readFileSync(path, "utf8"))
      .join("\n");

    const forbiddenImport =
      /(?:from|import\s*)\s*[('"](?:gsap|motion|framer-motion|better-auth|auth|@paddle|paddle|keygen)/;

    expect(forbiddenImport.test(source)).toBe(false);
  });

  it("uses bounded transition properties rather than transition all", () => {
    const css = [...filesBelow(stylesRoot, /\.css$/), ...filesBelow(uiRoot, /\.css$/)]
      .map((path) => readFileSync(path, "utf8"))
      .join("\n");

    expect(/transition\s*:\s*all\b/.test(css)).toBe(false);
  });

  it("keeps route-level catalogue and marketing typography on semantic roles", () => {
    const pageLevelCss = [
      ...filesBelow(`${uiRoot}/catalogue`, /\.css$/),
      ...filesBelow(`${uiRoot}/marketing`, /\.css$/),
    ]
      .map((path) => readFileSync(path, "utf8"))
      .join("\n");

    expect(/font-size\s*:\s*(?:\d|clamp\(\s*\d)/.test(pageLevelCss)).toBe(false);
  });

  it("keeps controlled and uncontrolled radio props structurally exclusive", () => {
    const source = readFileSync(`${uiRoot}/RadioGroup.tsx`, "utf8");

    expect(source).toMatch(
      /type ControlledRadioGroupProps = \{[\s\S]*?defaultValue\?: never;[\s\S]*?onChange: ChangeEventHandler<HTMLInputElement>;[\s\S]*?value: string;[\s\S]*?\};/,
    );
    expect(source).toMatch(
      /type UncontrolledRadioGroupProps = \{[\s\S]*?defaultValue\?: string;[\s\S]*?onChange\?: ChangeEventHandler<HTMLInputElement>;[\s\S]*?value\?: never;[\s\S]*?\};/,
    );
    expect(source).toContain("{...selectionProps}");
    expect(source).not.toMatch(/\n\s+checked=\{[^\n]+\}\n\s+defaultChecked=/);
  });

  it("keeps production primitive CSS below the Phase A raw-source budget", () => {
    const bytes = [
      ...filesBelow(stylesRoot, /\.css$/),
      ...filesBelow(uiRoot, /\.css$/).filter((path) => !path.includes("/catalogue/")),
    ].reduce((total, path) => total + statSync(path).size, 0);

    expect(bytes).toBeLessThanOrEqual(64 * 1024);
  });

  it("keeps the mixed-scene system deterministic and reserves the publication gate", () => {
    const primitives = readFileSync(`${stylesRoot}/primitives.css`, "utf8");
    const semantic = readFileSync(`${stylesRoot}/semantic.css`, "utf8");
    const components = readFileSync(`${stylesRoot}/components.css`, "utf8");
    const controls = readFileSync(`${uiRoot}/controls.module.css`, "utf8");
    const marketing = readFileSync(`${uiRoot}/marketing/marketing.module.css`, "utf8");
    const editorial = readFileSync(`${uiRoot}/editorial/editorial.module.css`, "utf8");
    const rootLayout = readFileSync(`${appRoot}/layout.tsx`, "utf8");
    const redesignedCss = [
      readFileSync(`${uiRoot}/layout.module.css`, "utf8"),
      readFileSync(`${uiRoot}/feedback.module.css`, "utf8"),
      readFileSync(`${uiRoot}/data.module.css`, "utf8"),
      editorial,
      marketing,
    ].join("\n");

    expect(primitives).toMatch(/--ipx-glacier:\s*#f3f7fc;/i);
    expect(primitives).toMatch(/--ipx-paper:\s*#ffffff;/i);
    expect(primitives).toMatch(/--ipx-route-ink:\s*#07111f;/i);
    expect(primitives).toMatch(/--ipx-deep-navy:\s*#0b1628;/i);
    expect(primitives).toMatch(/--ipx-signal-blue:\s*#2f7cf6;/i);
    expect(primitives).toMatch(/--ipx-qualified-mint:\s*#57d9b7;/i);
    expect(primitives).toMatch(/--ipx-gate-amber:\s*#a48635;/i);
    expect(primitives).toMatch(/--ipx-radius-control:\s*0\.875rem;/);
    expect(primitives).toMatch(/--ipx-radius-panel:\s*1\.25rem;/);
    expect(primitives).toMatch(/--ipx-radius-media:\s*1\.75rem;/);
    expect(primitives).toMatch(/--ipx-radius-earned-card:\s*1\.5rem;/);
    expect(primitives).toMatch(/--ipx-radius-earned-feature:\s*2rem;/);
    expect(primitives).toMatch(/--ipx-shadow-raised:\s*[\s\S]*?,[\s\S]*?--ipx-shadow-dialog:/);
    expect(semantic).toMatch(/--ipx-color-publication-gate:\s*var\(--ipx-gate-amber\);/);
    expect(semantic).toMatch(/--ipx-color-page:\s*var\(--ipx-glacier\);/);
    expect(semantic).toMatch(/--ipx-color-scene-near-black:\s*var\(--ipx-route-ink\);/);
    expect(semantic).toMatch(/--ipx-color-media-surface:\s*var\(--ipx-deep-navy\);/);
    expect(semantic).toMatch(/--ipx-color-action:\s*var\(--ipx-signal-blue\);/);
    expect(semantic).not.toMatch(/light-dark\(|prefers-color-scheme|\[data-theme=[^\]]+\]/);
    expect(rootLayout).toMatch(/colorScheme:\s*"light"/);
    expect(rootLayout).toMatch(/themeColor:\s*"#f3f7fc"/);
    expect(rootLayout).not.toContain("prefers-color-scheme");
    expect(components).toMatch(/:root,\s*\[data-theme\]/);
    expect(controls).toContain("border-radius: var(--ipx-radius-control)");
    expect(redesignedCss).not.toMatch(/var\(--ipx-color-(?:signal|on-signal|atmosphere)\)/);
    expect(marketing).not.toMatch(/(?:linear|radial)-gradient\(|repeat\(5|aperture::before/);
    expect(marketing).toContain(".release[data-publication-gate]");
    expect(readFileSync(`${uiRoot}/feedback.module.css`, "utf8")).not.toContain(
      "--ipx-color-publication-gate",
    );

    const mediaCard = selectorBlock(editorial, /\.mediaObjectCard\s*\{([^}]*)\}/);
    const mediaSurface = selectorBlock(editorial, /\.mediaObjectSurface\s*\{([^}]*)\}/);
    const media = selectorBlock(editorial, /\.mediaObjectMedia\s*\{([^}]*)\}/);
    expect(mediaCard).toContain("border-radius: var(--ipx-radius-earned-card)");
    expect(mediaCard).not.toContain("transform:");
    expect(mediaSurface).toContain("box-shadow: var(--ipx-shadow-earned-card)");
    expect(mediaSurface).toContain("border: var(--ipx-border-hairline)");
    expect(media).not.toContain("min-height:");
    expect(editorial).toMatch(
      /\.mediaObjectActionSurface:is\(:hover, :focus-visible\)\s*\{[^}]*transform:/s,
    );
    expect(editorial).not.toMatch(/\.mediaObjectCard(?::|\[)[^{]*\{[^}]*transform:/s);
    expect(editorial).toMatch(
      /\.mediaObjectLayout\s*\{[^}]*grid-template-columns:\s*minmax\(0,\s*1fr\)/s,
    );
    expect(editorial).toMatch(
      /@media \(min-width: 64rem\)[\s\S]*\.mediaObjectLayout\s*\{[^}]*repeat\(12/,
    );
    expect(editorial).toMatch(
      /data-media-layout="crop"[^}]*\.mediaObjectMedia\s*\{[^}]*aspect-ratio:/s,
    );
    expect(editorial).not.toMatch(
      /data-media-layout="intrinsic"[^}]*\.mediaObjectMedia(?:\s*>\s*\*)?\s*\{[^}]*min-height:/s,
    );
    expect(editorial).not.toMatch(/(?:linear|radial)-gradient\(|--ipx-color-publication-gate/);
  });
});

describe("public token contract", () => {
  it("keeps the typed token API aligned with the documented public namespace", () => {
    const tokenReference = readFileSync(`${stylesRoot}/TOKENS.md`, "utf8");
    const publicReference = tokenReference.split("## Private palette construction values")[0];
    const documented = [...new Set(publicReference?.match(/--ipx-[a-z0-9-]+/g) ?? [])].toSorted();
    const typed = [...new Set(publicTokenVariables)].toSorted();

    expect(typed).toEqual(documented);
  });
});

describe("semantic colour contrast", () => {
  const primitives = readFileSync(`${stylesRoot}/primitives.css`, "utf8");
  const semantic = readFileSync(`${stylesRoot}/semantic.css`, "utf8");
  const components = readFileSync(`${stylesRoot}/components.css`, "utf8");
  const raw = declarationMap(selectorBlock(primitives, /:root\s*\{([^}]*)\}/));
  const base = declarationMap(selectorBlock(semantic, /:root\s*\{([^}]*)\}/));
  const component = declarationMap(
    selectorBlock(components, /:root,\s*\[data-theme\]\s*\{([^}]*)\}/),
  );
  const variables = new Map([...raw, ...base, ...component]);

  const textPairs = [
    ["--ipx-color-text", "--ipx-color-page", 4.5],
    ["--ipx-color-text-muted", "--ipx-color-page", 4.5],
    ["--ipx-color-text-subtle", "--ipx-color-page", 4.5],
    ["--ipx-color-success", "--ipx-color-page", 4.5],
    ["--ipx-color-warning", "--ipx-color-page", 4.5],
    ["--ipx-color-danger", "--ipx-color-page", 4.5],
    ["--ipx-color-on-action", "--ipx-color-action", 4.5],
    ["--ipx-color-on-action", "--ipx-color-action-hover", 4.5],
    ["--ipx-color-on-action", "--ipx-color-action-pressed", 4.5],
    ["--ipx-color-link", "--ipx-color-page", 4.5],
    ["--ipx-color-on-publication-gate", "--ipx-color-publication-gate", 4.5],
    ["--ipx-color-publication-gate", "--ipx-color-page", 3],
    ["--ipx-color-on-scene-near-black", "--ipx-color-scene-near-black", 4.5],
    ["--ipx-color-on-scene-near-black-muted", "--ipx-color-scene-near-black", 4.5],
    ["--ipx-color-on-scene-light", "--ipx-color-scene-white", 4.5],
    ["--ipx-color-on-scene-light", "--ipx-color-scene-light", 4.5],
    ["--ipx-color-on-scene-light-muted", "--ipx-color-scene-white", 4.5],
    ["--ipx-color-on-scene-light-muted", "--ipx-color-scene-light", 4.5],
    ["--ipx-color-active-text", "--ipx-color-active-surface", 4.5],
    ["--ipx-color-media-active-path", "--ipx-color-media-surface", 3],
    ["--ipx-color-evidence-plate-text", "--ipx-color-evidence-plate", 4.5],
    ["--ipx-color-evidence-plate-muted", "--ipx-color-evidence-plate", 4.5],
    ["--ipx-color-status-info", "--ipx-color-page", 4.5],
    ["--ipx-color-status-observed", "--ipx-color-page", 4.5],
    ["--ipx-color-process-indigo", "--ipx-color-page", 4.5],
    ["--ipx-color-current-signal", "--ipx-color-page", 4.5],
    ["--ipx-color-qualified", "--ipx-color-page", 4.5],
    ["--ipx-color-action-required", "--ipx-color-page", 4.5],
    ["--ipx-color-failure", "--ipx-color-page", 4.5],
    ["--ipx-color-on-signal", "--ipx-color-signal", 4.5],
    ["--ipx-color-on-selection", "--ipx-color-selection", 4.5],
    ["--ipx-color-on-danger", "--ipx-color-danger", 4.5],
    ["--ipx-field-text", "--ipx-field-bg", 4.5],
    ["--ipx-field-border", "--ipx-field-bg", 3],
    ["--ipx-color-focus", "--ipx-color-page", 3],
  ] as const;

  it.each(textPairs)(`%s against %s meets %s:1`, (foreground, background, threshold) => {
    const ratio = contrastRatio(
      resolveHex(foreground, variables),
      resolveHex(background, variables),
    );

    expect(ratio).toBeGreaterThanOrEqual(threshold);
  });

  it("keeps the qualified mint legible on the authored deep scene", () => {
    expect(
      contrastRatio(
        resolveHex("--ipx-qualified-mint", variables),
        resolveHex("--ipx-route-ink", variables),
      ),
    ).toBeGreaterThanOrEqual(4.5);
  });
});
