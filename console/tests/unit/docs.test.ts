import { readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import { docsNav } from "@/app/docs/nav";
import { hrefForFile, internalLinks, parseDoc } from "@/docs/content";
import { excerpt, searchDocs, type SearchEntry } from "@/docs/search";

const appDir = fileURLToPath(new URL("../../src/app", import.meta.url));
const srcDir = fileURLToPath(new URL("../../src", import.meta.url));
const docsDir = join(appDir, "docs");

function walk(dir: string, keep: (name: string) => boolean): string[] {
  return readdirSync(dir).flatMap((name) => {
    const p = join(dir, name);
    return statSync(p).isDirectory() ? walk(p, keep) : keep(name) ? [p] : [];
  });
}

// Every route in the application: page files, with route groups such as (site) removed.
const pageFiles = walk(appDir, (n) => n === "page.tsx" || n === "page.mdx");
const routeOf = (file: string) => {
  const dir = relative(appDir, file).replace(/\\/g, "/").replace(/\/?page\.(tsx|mdx)$/, "");
  const path = dir
    .split("/")
    .filter((seg) => seg && !/^\(.*\)$/.test(seg))
    .join("/");
  return `/${path}`;
};
const routes = new Map(pageFiles.map((f) => [routeOf(f), f]));
routes.set("/docs/search-index.json", join(docsDir, "search-index.json/route.ts"));

const mdxFiles = walk(docsDir, (n) => n === "page.mdx");
const docs = new Map(mdxFiles.map((f) => [hrefForFile(relative(docsDir, f)), parseDoc(readFileSync(f, "utf8"))]));

function anchorsOf(file: string): Set<string> {
  const source = readFileSync(file, "utf8");
  if (file.endsWith(".mdx")) return new Set(parseDoc(source).sections.map((s) => s.anchor));
  return new Set([...source.matchAll(/\bid=["']([^"']+)["']/g)].map((m) => m[1] ?? ""));
}

describe("documentation structure", () => {
  it("has a page for every navigation entry and an entry for every page", () => {
    const navHrefs = docsNav.flatMap((s) => s.pages.map((p) => p.href));
    expect(new Set(navHrefs).size).toBe(navHrefs.length);
    expect([...docs.keys()].sort()).toEqual([...navHrefs].sort());
  });

  it("gives every page a title and at least one section", () => {
    for (const [href, doc] of docs) {
      expect(doc.title, href).not.toBe("");
      expect(doc.sections.length, href).toBeGreaterThan(0);
    }
  });

  it("uses no em dashes", () => {
    for (const f of mdxFiles) expect(readFileSync(f, "utf8").includes("—"), f).toBe(false);
  });
});

describe("internal links", () => {
  const sources = [...mdxFiles, ...walk(srcDir, (n) => n.endsWith(".tsx") || n === "nav.ts")];
  const broken: string[] = [];
  for (const file of sources) {
    for (const link of internalLinks(readFileSync(file, "utf8"))) {
      const [path = "", anchor] = link.split("#");
      const target = routes.get(path.replace(/\/$/, "") || "/");
      if (!target) broken.push(`${relative(srcDir, file)}: ${link} (no such page)`);
      else if (anchor && !anchorsOf(target).has(anchor)) broken.push(`${relative(srcDir, file)}: ${link} (no such anchor)`);
    }
  }
  it("all resolve to an existing page and anchor", () => {
    expect(broken).toEqual([]);
  });
  it("were actually found", () => {
    const count = sources.reduce((n, f) => n + internalLinks(readFileSync(f, "utf8")).length, 0);
    expect(count).toBeGreaterThan(50);
  });
});

describe("parseDoc", () => {
  it("splits sections and strips Markdown", () => {
    const doc = parseDoc('export const metadata = { title: "T" };\n\n# Title\n\nIntro `code`.\n\n## The `assay.status` key\n\n| a | b |\n| --- | --- |\n| x | y |\n\n```\nforge build\n```\n');
    expect(doc.title).toBe("Title");
    expect(doc.sections[0]?.text).toBe("Intro code.");
    expect(doc.sections[1]?.heading).toBe("The assay.status key");
    expect(doc.sections[1]?.anchor).toBe("the-assaystatus-key");
    expect(doc.sections[1]?.text).toContain("forge build");
  });
});

describe("searchDocs", () => {
  const index: SearchEntry[] = [
    { href: "/docs/a", page: "Bonds", heading: "Rules", text: "Native ETH, at least the minimum bond." },
    { href: "/docs/b", page: "Violations", heading: "The reporter", text: "The bond is frozen and the reporter gets a bounty." },
    { href: "/docs/c", page: "Glossary", heading: "", text: "Pips are millionths." },
  ];
  it("requires every term and ranks title matches first", () => {
    const r = searchDocs(index, "bond");
    expect(r.map((x) => x.href)).toEqual(["/docs/a", "/docs/b"]);
    expect(searchDocs(index, "bond pips")).toEqual([]);
  });
  it("matches word prefixes and ignores one-letter noise", () => {
    expect(searchDocs(index, "report")[0]?.href).toBe("/docs/b");
    expect(searchDocs(index, "a")).toEqual([]);
  });
  it("finds real documentation content", () => {
    const real: SearchEntry[] = [...docs].flatMap(([href, d]) =>
      d.sections.map((s) => ({ href: s.anchor ? `${href}#${s.anchor}` : href, page: d.title, heading: s.heading, text: s.text })),
    );
    expect(searchDocs(real, "custom curve")[0]).toBeDefined();
    expect(searchDocs(real, "canonicalHook").some((r) => r.href.startsWith("/docs/architecture/resolver"))).toBe(true);
    expect(searchDocs(real, "unbond").some((r) => r.href.startsWith("/docs/operators/bond"))).toBe(true);
  });
  it("builds excerpts around the match", () => {
    expect(excerpt("x".repeat(100) + " target here", ["target"])).toContain("target here");
  });
});
