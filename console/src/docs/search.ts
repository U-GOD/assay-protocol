// Documentation search over the build-time index. Every query word must match (by word prefix) somewhere in the
// entry; matches in the page title and the section heading rank higher than matches in body text.
export interface SearchEntry {
  href: string;
  page: string;
  heading: string;
  text: string;
}

export interface SearchResult extends SearchEntry {
  score: number;
  excerpt: string;
}

const words = (s: string) => s.toLowerCase().match(/[a-z0-9]+/g) ?? [];

function hits(haystack: string[], term: string): number {
  return haystack.filter((w) => w.startsWith(term)).length;
}

export function searchDocs(index: readonly SearchEntry[], query: string, limit = 8): SearchResult[] {
  const terms = words(query).filter((t) => t.length > 1 || /\d/.test(t));
  if (terms.length === 0) return [];
  const results: SearchResult[] = [];
  for (const e of index) {
    const page = words(e.page);
    const heading = words(e.heading);
    const body = words(e.text);
    let score = 0;
    let all = true;
    for (const t of terms) {
      const s = hits(page, t) * 6 + hits(heading, t) * 4 + Math.min(hits(body, t), 5);
      if (s === 0) {
        all = false;
        break;
      }
      score += s;
    }
    if (all) results.push({ ...e, score, excerpt: excerpt(e.text, terms) });
  }
  return results.sort((a, b) => b.score - a.score || a.href.localeCompare(b.href)).slice(0, limit);
}

/** About 160 characters of body text around the first matching term. */
export function excerpt(text: string, terms: readonly string[]): string {
  const lower = text.toLowerCase();
  const at = Math.min(...terms.map((t) => lower.indexOf(t)).filter((i) => i >= 0), text.length);
  const start = Math.max(0, at === text.length ? 0 : at - 50);
  const slice = text.slice(start, start + 160).trim();
  return `${start > 0 ? "... " : ""}${slice}${start + 160 < text.length ? " ..." : ""}`;
}
