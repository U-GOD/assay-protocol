// Pure helpers over documentation MDX sources, shared by the build-time search index and the link-check test.
// Heading anchors are computed with the same slugify as the rendered headings (mdx-components.tsx).
import { slugify } from "@/components/slug";

export interface DocSection {
  heading: string;
  anchor: string;
  text: string;
}

export interface ParsedDoc {
  title: string;
  sections: DocSection[];
}

/** `page.mdx` path relative to src/app/docs, to its URL. */
export function hrefForFile(relative: string): string {
  const dir = relative.replace(/\\/g, "/").replace(/(^|\/)page\.mdx$/, "");
  return dir ? `/docs/${dir}` : "/docs";
}

/** Inline Markdown to plain text: code ticks, emphasis, links and HTML or JSX tags removed. */
export function plainInline(s: string): string {
  return s
    .replace(/`([^`]*)`/g, "$1")
    .replace(/\[([^\]]*)\]\([^)]*\)/g, "$1")
    .replace(/<[^>]+>/g, "")
    .replace(/[*_]{1,2}([^*_]+)[*_]{1,2}/g, "$1")
    .replace(/&apos;/g, "'")
    .trim();
}

/** Splits a page into its title (the `#` heading) and sections at `##` and `###` headings. */
export function parseDoc(source: string): ParsedDoc {
  const lines = source.replace(/\r\n/g, "\n").split("\n");
  let title = "";
  const sections: DocSection[] = [];
  let current: DocSection = { heading: "", anchor: "", text: "" };
  let fence = false;
  for (const line of lines) {
    if (/^```/.test(line)) {
      fence = !fence;
      continue;
    }
    if (fence) {
      current.text += ` ${line.trim()}`;
      continue;
    }
    if (/^export const /.test(line) || /^import /.test(line)) continue;
    const h1 = /^# (.+)$/.exec(line);
    if (h1?.[1] && !title) {
      title = plainInline(h1[1]);
      continue;
    }
    const h = /^#{2,3} (.+)$/.exec(line);
    if (h?.[1]) {
      sections.push(current);
      const heading = plainInline(h[1]);
      current = { heading, anchor: slugify(heading), text: "" };
      continue;
    }
    const text = plainInline(line.replace(/^\s*([-|>]|\d+\.)\s*/, "").replace(/\|/g, " "));
    if (text && !/^-+$/.test(text)) current.text += ` ${text}`;
  }
  sections.push(current);
  return {
    title,
    sections: sections
      .map((s) => ({ ...s, text: s.text.replace(/\s+/g, " ").trim() }))
      .filter((s) => s.heading || s.text),
  };
}

/** Internal links in a source: Markdown `](/path#anchor)` and JSX `href="/path#anchor"`. */
export function internalLinks(source: string): string[] {
  const md = [...source.matchAll(/\]\((\/[^)\s]*)\)/g)].map((m) => m[1] ?? "");
  const jsx = [...source.matchAll(/href=["'](\/[^"']*)["']/g)].map((m) => m[1] ?? "");
  return [...md, ...jsx];
}
