// Compressed JavaScript report for the production build (run after `pnpm build`).
// For every prerendered HTML page, collects the script chunks it references. Chunks referenced by every page are
// the shared baseline (the Next.js and React runtime plus the root layout); the rest are page-specific. Sizes are
// gzip level 9, as a stable stand-in for transfer size. Budget (IMPLEMENTATION_PLAN.md, approved 2026-12-05):
// page-specific JavaScript under 30 KB compressed. Exits with status 1 if any page exceeds it. Chunks that no
// prerendered page references (loaded on demand, such as the fixture adapter, or used only by dynamic routes) are
// listed separately so nothing is left out silently.
import { readFileSync, readdirSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import { gzipSync } from "node:zlib";

// Usage: node scripts/js-report.mjs [build directory, default .next]; the fixture build is .next-fixture.
const root = join(new URL("../", import.meta.url).pathname, process.argv[2] ?? ".next");
const appDir = join(root, "server/app");
const BUDGET = 30 * 1024;

function htmlFiles(dir) {
  return readdirSync(dir).flatMap((name) => {
    const p = join(dir, name);
    if (statSync(p).isDirectory()) return htmlFiles(p);
    return name.endsWith(".html") && !name.startsWith("_") ? [p] : [];
  });
}

const sizes = new Map();
function gz(chunk) {
  if (!sizes.has(chunk)) sizes.set(chunk, gzipSync(readFileSync(join(root, chunk.replace(/^\/_next\//, "")))).length);
  return sizes.get(chunk);
}

const pages = htmlFiles(appDir).map((file) => {
  const html = readFileSync(file, "utf8");
  const chunks = [...new Set(html.match(/\/_next\/static\/chunks\/[^"'\s]+\.js/g) ?? [])];
  const route = "/" + relative(appDir, file).replace(/\.html$/, "").replace(/(^|\/)index$/, "");
  return { route: route === "/" ? "/" : route.replace(/\/$/, ""), chunks };
});
if (pages.length === 0) throw new Error("No prerendered pages found; run `pnpm build` first.");

const shared = pages[0].chunks.filter((c) => pages.every((p) => p.chunks.includes(c)));
const sharedBytes = shared.reduce((n, c) => n + gz(c), 0);
const kb = (n) => `${(n / 1024).toFixed(1)} KB`;

console.log(`Shared baseline (framework and root layout): ${kb(sharedBytes)} in ${shared.length} chunks`);
console.log("route".padEnd(40) + "page-specific".padStart(15) + "total".padStart(12));
let over = 0;
for (const p of pages.sort((a, b) => a.route.localeCompare(b.route))) {
  const own = p.chunks.filter((c) => !shared.includes(c)).reduce((n, c) => n + gz(c), 0);
  if (own > BUDGET) over++;
  console.log(p.route.padEnd(40) + kb(own).padStart(15) + kb(own + sharedBytes).padStart(12) + (own > BUDGET ? "  OVER BUDGET" : ""));
}
const referenced = new Set(pages.flatMap((p) => p.chunks));
const chunkDir = join(root, "static/chunks");
const unreferenced = readdirSync(chunkDir)
  .filter((n) => n.endsWith(".js"))
  .map((n) => `/_next/static/chunks/${n}`)
  .filter((c) => !referenced.has(c));
console.log(
  `Not referenced by any prerendered page (loaded on demand, or used only by dynamic routes): ${unreferenced.length} chunks, ` +
    `${kb(unreferenced.reduce((n, c) => n + gz(c), 0))} in total.`,
);
console.log(`Budget: page-specific under ${kb(BUDGET)}. ${over === 0 ? "All pages within budget." : `${over} page(s) over budget.`}`);
process.exit(over === 0 ? 0 : 1);
