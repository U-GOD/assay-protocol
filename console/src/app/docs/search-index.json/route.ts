// The documentation search index, generated at build time from the MDX sources and served as a static file.
import { readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import { hrefForFile, parseDoc } from "@/docs/content";
import type { SearchEntry } from "@/docs/search";

export const dynamic = "force-static";

function mdxFiles(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const p = join(dir, name);
    if (statSync(p).isDirectory()) return mdxFiles(p);
    return name === "page.mdx" ? [p] : [];
  });
}

export function GET() {
  const docsDir = join(process.cwd(), "src/app/docs");
  const entries: SearchEntry[] = [];
  for (const file of mdxFiles(docsDir)) {
    const href = hrefForFile(relative(docsDir, file));
    const doc = parseDoc(readFileSync(file, "utf8"));
    for (const s of doc.sections) {
      entries.push({ href: s.anchor ? `${href}#${s.anchor}` : href, page: doc.title, heading: s.heading, text: s.text });
    }
  }
  return Response.json(entries);
}
