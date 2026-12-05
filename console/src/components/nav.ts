// Navigation entries. A route is listed only once it exists, so no link leads to an unbuilt page.
// Milestones F5 and F6 add the application routes.
export const siteNav: readonly { href: string; label: string }[] = [
  { href: "/protocol", label: "Protocol" },
  { href: "/how-it-works", label: "How it works" },
  { href: "/security", label: "Security" },
  { href: "/docs", label: "Documentation" },
];

export const appNav: readonly { href: string; label: string }[] = [{ href: "/app", label: "Overview" }];

export const repositoryUrl = "https://github.com/U-GOD/assay-protocol";
