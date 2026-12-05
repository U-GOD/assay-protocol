import createMDX from "@next/mdx";
import type { NextConfig } from "next";

// Documentation pages are MDX files under src/app/docs. remark-gfm adds Markdown tables (build time only, no client
// JavaScript). Heading ids and code blocks are produced by the components in mdx-components.tsx. Plugins are named
// as strings so the configuration stays serializable for Turbopack.
const nextConfig: NextConfig = {
  pageExtensions: ["ts", "tsx", "mdx"],
  reactStrictMode: true,
  poweredByHeader: false,
};

const withMDX = createMDX({ options: { remarkPlugins: [["remark-gfm", {}]] } });

export default withMDX(nextConfig);
