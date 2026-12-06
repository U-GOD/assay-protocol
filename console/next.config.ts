import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import createMDX from "@next/mdx";
import type { NextConfig } from "next";

// Documentation pages are MDX files under src/app/docs. remark-gfm adds Markdown tables (build time only, no client
// JavaScript). Heading ids and code blocks are produced by the components in mdx-components.tsx. Plugins are named
// as strings so the configuration stays serializable for Turbopack.
//
// ASSAY_DIST_DIR lets a second build live beside the default one: the fixture build (NEXT_PUBLIC_ASSAY_DATA=fixture)
// goes to .next-fixture, so the end-to-end suite can serve both. See the build:fixture and start:fixture scripts.
//
// NEXT_PUBLIC_ASSAY_DATA always gets a value ("none" when unset). Next inlines only defined variables; with a value,
// the fixture branch in src/protocol/index.ts is constant false outside fixture builds and the adapter is not emitted.
//
// SDK builds (NEXT_PUBLIC_ASSAY_DATA=sdk) read the deployment manifest from ASSAY_MANIFEST, by default the DevStack
// manifest contracts/deployments/local.json, and inline it as NEXT_PUBLIC_ASSAY_MANIFEST. Addresses therefore come
// only from the manifest. A missing manifest fails the build instead of producing an application without data.
const data = process.env.NEXT_PUBLIC_ASSAY_DATA || "none";

function manifest(): string {
  if (data !== "sdk") return "";
  const path = resolve(process.env.ASSAY_MANIFEST || "../contracts/deployments/local.json");
  try {
    return JSON.stringify(JSON.parse(readFileSync(path, "utf8")));
  } catch (e) {
    throw new Error(`SDK build: cannot read the deployment manifest at ${path}. Deploy DevStack first (docs/frontend/DEVSTACK.md) or set ASSAY_MANIFEST. ${String(e)}`);
  }
}

const nextConfig: NextConfig = {
  distDir: process.env.ASSAY_DIST_DIR ?? ".next",
  env: { NEXT_PUBLIC_ASSAY_DATA: data, NEXT_PUBLIC_ASSAY_MANIFEST: manifest() },
  pageExtensions: ["ts", "tsx", "mdx"],
  reactStrictMode: true,
  poweredByHeader: false,
};

const withMDX = createMDX({ options: { remarkPlugins: [["remark-gfm", {}]] } });

export default withMDX(nextConfig);
