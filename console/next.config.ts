import createMDX from "@next/mdx";
import type { NextConfig } from "next";

// Documentation pages are MDX files under src/app/docs. No remark or rehype plugins: heading ids and
// code blocks are produced by the components in mdx-components.tsx, so the content stays plain MDX.
const nextConfig: NextConfig = {
  pageExtensions: ["ts", "tsx", "mdx"],
  reactStrictMode: true,
  poweredByHeader: false,
};

const withMDX = createMDX({});

export default withMDX(nextConfig);
