import createMDX from "@next/mdx";
import type { NextConfig } from "next";

// Documentation pages are MDX files under src/app/docs. remark-gfm adds Markdown tables (build time only, no client
// JavaScript). Heading ids and code blocks are produced by the components in mdx-components.tsx. Plugins are named
// as strings so the configuration stays serializable for Turbopack.
//
// ASSAY_DIST_DIR lets a second build live beside the default one: the fixture build (NEXT_PUBLIC_ASSAY_DATA=fixture)
// goes to .next-fixture, so the end-to-end suite can serve both. See the build:fixture and start:fixture scripts.
const nextConfig: NextConfig = {
  distDir: process.env.ASSAY_DIST_DIR ?? ".next",
  pageExtensions: ["ts", "tsx", "mdx"],
  reactStrictMode: true,
  poweredByHeader: false,
};

const withMDX = createMDX({ options: { remarkPlugins: [["remark-gfm", {}]] } });

export default withMDX(nextConfig);
