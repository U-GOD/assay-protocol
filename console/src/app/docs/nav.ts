// Documentation navigation: the sidebar, and the order of the previous and next links. Structure follows
// docs/frontend/ROUTES.md section 3. Every entry must have a page.mdx and every page.mdx an entry (checked by
// tests/unit/docs.test.ts).
export interface DocsSection {
  title: string;
  pages: readonly { href: string; label: string }[];
}

const section = (title: string, base: string, pages: [string, string][]): DocsSection => ({
  title,
  pages: pages.map(([slug, label]) => ({ href: slug ? `${base}/${slug}` : base, label })),
});

export const docsNav: readonly DocsSection[] = [
  section("Getting started", "/docs", [
    ["", "Introduction"],
    ["concepts", "Core concepts"],
    ["quickstart", "Quickstart"],
    ["networks", "Networks and status"],
    ["requirements", "Requirements"],
    ["limitations", "Limitations"],
  ]),
  section("Protocol concepts", "/docs/concepts", [
    ["hook-identity", "Hook identity"],
    ["ens", "ENS names"],
    ["hallmarks", "Hallmarks"],
    ["envelope", "The cost envelope"],
    ["bonds", "Bonds"],
    ["baseline", "The baseline"],
    ["measurement", "Measurement"],
    ["violations", "Violations"],
    ["suspension", "Suspension and revocation"],
    ["reviews", "Reviews"],
  ]),
  section("Architecture", "/docs/architecture", [
    ["overview", "Overview"],
    ["contracts", "Contracts"],
    ["router", "AssayRouter"],
    ["curvemeter", "CurveMeter"],
    ["registry", "AssayRegistry"],
    ["bondvault", "BondVault"],
    ["resolver", "AssayResolver"],
    ["ens", "ENS integration"],
    ["lifecycle", "Hook lifecycle"],
    ["failures", "Failure modes"],
    ["trust", "Trust model"],
  ]),
  section("Hook operator guide", "/docs/operators", [
    ["prepare", "Prepare your hook"],
    ["register", "Register"],
    ["hallmark", "Choose and change a hallmark"],
    ["bond", "Bond and activate"],
    ["supported-paths", "Supported swap paths"],
    ["monitor", "Monitor your hook"],
    ["violations", "After a violation"],
  ]),
  section("User guide", "/docs/users", [
    ["wallet", "Wallets"],
    ["discover", "Discover hooks"],
    ["assurance", "Read a hook's assurance"],
    ["swap", "Make a guarded swap"],
    ["results", "Read the result"],
    ["failures", "When a swap fails"],
  ]),
  section("Developers", "/docs/developers", [
    ["install", "Install"],
    ["repository", "Repository layout"],
    ["local", "Run the console locally"],
    ["devstack", "Local stack (DevStack)"],
    ["foundry", "Foundry workflows"],
    ["sdk", "SDK"],
    ["interfaces", "Contract interfaces"],
    ["events", "Consuming events"],
    ["errors", "Handling errors"],
    ["examples", "Examples"],
    ["testing", "Testing"],
  ]),
  section("Security", "/docs/security", [
    ["threat-model", "Threat model"],
    ["assumptions", "Assumptions"],
    ["measurement", "Measurement safety"],
    ["tokens", "Tokens"],
    ["failures", "Failure handling"],
    ["limitations", "Known limitations"],
  ]),
  section("Reference", "/docs/reference", [
    ["addresses", "Addresses"],
    ["abis", "ABIs"],
    ["sdk", "SDK reference"],
    ["events", "Events"],
    ["errors", "Errors"],
    ["parameters", "Parameters"],
    ["glossary", "Glossary"],
  ]),
];
