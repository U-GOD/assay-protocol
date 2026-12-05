// Navigation entries. A route is listed only once it exists, so no link leads to an unbuilt page.
// F5 added the read-only application routes; F6 added Swap.
export const siteNav: readonly { href: string; label: string }[] = [
  { href: "/protocol", label: "Protocol" },
  { href: "/how-it-works", label: "How it works" },
  { href: "/security", label: "Security" },
  { href: "/docs", label: "Documentation" },
];

export const appNav: readonly { href: string; label: string }[] = [
  { href: "/app", label: "Overview" },
  { href: "/app/hooks", label: "Hooks" },
  { href: "/app/swap", label: "Swap" },
  { href: "/app/activity", label: "Activity" },
  { href: "/app/reviews", label: "Reviews" },
];

export const repositoryUrl = "https://github.com/U-GOD/assay-protocol";
