// Navigation entries. A route is listed only once it exists, so no link leads to an unbuilt page.
// Milestone F3 adds Protocol, How it works and Security; F5 and F6 add the application routes.
export const siteNav: readonly { href: string; label: string }[] = [{ href: "/docs", label: "Documentation" }];

export const appNav: readonly { href: string; label: string }[] = [{ href: "/app", label: "Overview" }];

export const repositoryUrl = "https://github.com/U-GOD/assay-protocol";
