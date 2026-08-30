import { readFileSync, readdirSync, statSync } from "node:fs";
import { join, relative, sep } from "node:path";

import { describe, expect, it } from "vitest";
import { z } from "zod";

// cspell:words xlink

const brandManifestSchema = z.object({
  assets: z.array(z.object({ path: z.string() })),
  componentProvenance: z.object({
    AuthorityToClientMap: z.object({
      hostContexts: z.array(z.string()),
      staticProjection: z.string(),
    }),
  }),
});

const brandRoot = join(process.cwd(), "public", "brand");
const manifest = brandManifestSchema.parse(
  JSON.parse(readFileSync(join(brandRoot, "manifest.json"), "utf8")),
);

function listAssetFiles(directory: string): string[] {
  return readdirSync(directory).flatMap((entry) => {
    const path = join(directory, entry);
    return statSync(path).isDirectory() ? listAssetFiles(path) : [path];
  });
}

describe("public brand assets", () => {
  it("lists every public binary or SVG exactly once in the manifest", () => {
    const actual = listAssetFiles(brandRoot)
      .filter((path) => !path.endsWith("README.md") && !path.endsWith("manifest.json"))
      .map((path) => `/brand/${relative(brandRoot, path).split(sep).join("/")}`)
      .toSorted();
    const listed = manifest.assets.map((asset) => asset.path).toSorted();

    expect(new Set(listed).size).toBe(listed.length);
    expect(listed).toEqual(actual);
  });

  it("keeps all authored SVGs free of active or external content", () => {
    const svgPaths = listAssetFiles(brandRoot).filter((path) => path.endsWith(".svg"));
    const forbidden = [
      /<script\b/i,
      /\son(?:animation|begin|blur|click|end|error|focus|key|load|mouse|pointer|repeat|touch|transition|wheel)[a-z]*\s*=/i,
      /<foreignObject\b/i,
      /<image\b/i,
      /<filter\b/i,
      /<metadata\b/i,
      /(?:href|xlink:href)=["'](?!#)/i,
      /(?:data|javascript):/i,
      /url\((?!["']?#)/i,
    ];

    for (const path of svgPaths) {
      const source = readFileSync(path, "utf8");
      for (const pattern of forbidden) expect(source).not.toMatch(pattern);
    }
  });

  it("binds the laptop export to all four component-owned host contexts", () => {
    const provenance = manifest.componentProvenance.AuthorityToClientMap;
    const source = readFileSync(
      join(brandRoot, "grammar", "authority", "authority-map-laptop.svg"),
      "utf8",
    );
    const labelSizes = [...source.matchAll(/font-size="(\d+)"/g)].map((match) => Number(match[1]));

    expect(provenance.hostContexts).toEqual(["laptop", "display", "mini", "studio"]);
    expect(provenance.staticProjection).toBe("/brand/grammar/authority/authority-map-laptop.svg");
    expect(Math.min(...labelSizes)).toBeGreaterThanOrEqual(14);
    expect(source).toContain("One selected illustration");
    expect(source).toContain("Not a concurrent-client claim.");
    expect(source).toContain("Stop / reconcile");
    expect(source).not.toMatch(/phone|Apple logo|compatible|supported model/i);
  });
});
