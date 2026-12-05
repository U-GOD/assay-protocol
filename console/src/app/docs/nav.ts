// Documentation navigation. Pages are listed only once written (milestone F4 adds the rest of the
// structure in docs/frontend/ROUTES.md section 3), so the sidebar never leads to an empty page.
export interface DocsSection {
  title: string;
  pages: readonly { href: string; label: string }[];
}

export const docsNav: readonly DocsSection[] = [
  { title: "Getting started", pages: [{ href: "/docs", label: "Introduction" }] },
];
