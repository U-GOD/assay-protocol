# Assay frontend: implementation plan

Status: approved scope (maintainer decisions of 2026-12-05: DS-1, FD-1 to FD-4, FT-1). Progress is tracked only in `docs/frontend/STATUS.md`. Read `AGENTS.md`, then `docs/frontend/STATUS.md`, then the milestone below.

## 1. Fixed decisions

| ID | Decision |
|---|---|
| DS-1 | Assay office direction. Light theme: ivory and verdigris; dark theme: basalt and patina. Schibsted Grotesk, IBM Plex Sans, IBM Plex Mono. Rendered screens must pass visual inspection before the system is final. |
| FD-1 | The SDK (`sdk/`, M4.2) stays with Cursor. The console builds against `docs/frontend/SDK_BOUNDARY.md`, uses clearly labeled fixtures for isolated UI work, and contains no protocol logic. |
| FD-2 | The frontend lives in `console/` (allowed by `AGENTS.md` section 5). One Next.js application with three route trees: site, `app`, `docs`. |
| FD-3 | `contracts/script/DevStack.s.sol` provides the local environment with real contracts and fixture hooks. No production contract changes. |
| FD-4 | Trader screens first; operator screens at `/app/operate` last. |
| FT-1 | Accessibility guidance from `addyosmani/web-quality-skills` applied (`DESIGN_SYSTEM.md` section 9, plus skip links, focus not obscured, consistent help, redundant entry). Tooling discovery is closed. |

Pinned versions (chosen 2026-12-05, each released at least 14 days earlier):
- next and @next/mdx 16.4.6;
- react and react-dom 19.3.1;
- typescript 6.0.3;
- @types/react and @types/react-dom 19.3.0;
- @types/node 26.6.6;
- @mdx-js/loader and @mdx-js/react 3.1.1;
- @types/mdx 2.0.14;
- remark-gfm 4.0.1 (added in F4, for Markdown tables in the documentation);
- vitest 5.1.1;
- @playwright/test 1.65.1;
- @axe-core/playwright 4.14.0.

@tanstack/react-query 5.108.2 was added in F5 as the read cache the architecture specifies (wagmi needs it as a peer dependency). wagmi 3.7.11 and viem 2.58.3 were added in F6, pinned the same way; the wallet code loads on demand. minisearch was planned for search but is not used: F4 search is a small function over an index built from the MDX sources, which needs no dependency.

## 2. Working rules

- One file per commit; `git add -- <path>` only; meaningful messages (`AGENTS.md` section 14). Do not push.
- No protocol logic in `console/` (FD-1). No addresses in components.
- No polling. No RPC in unit tests. No full-suite reruns: run the tests of the milestone, plus one end-to-end pass at the end of the milestone.
- Every chain-derived value shows its block. Every fixture-derived screen shows the fixture banner.
- Copy follows `DESIGN_SYSTEM.md` section 8: no em dashes, no emoji, no claims beyond the contracts.
- Update `docs/frontend/STATUS.md` at the end of each milestone, with commands and results.
- JavaScript budget (maintainer decision of 2026-12-05, replacing the original 90 KB total): each page's own compressed JavaScript stays under 30 KB, beyond the shared Next.js and React framework baseline. `pnpm --filter console report:js` (or `report:js .next-fixture` for the fixture build) reports three figures (the shared framework baseline, each page's own JavaScript, and the total) and fails if a page exceeds the budget. Site and documentation content stays server-rendered; client JavaScript is added only for a clear functional need, and never reduced by hiding functionality or weakening checks.

## 3. Milestones

### F1. Workspace and console foundation

- **Objective**: a running console with the design system, the three layouts and navigation, the landing and documentation foundations, the boundary types, and the test harness.
- **Files**:
  - root: `package.json`, `pnpm-workspace.yaml`, `.gitignore` (adds `node_modules`, `.next`, test output);
  - `console/`:
    - `package.json`, `tsconfig.json`, `next.config.ts`, `mdx-components.tsx`;
    - `src/design/tokens.css`, `src/design/global.css`;
    - `src/app/layout.tsx` (fonts, theme), `src/app/(site)/layout.tsx`, `src/app/(site)/page.tsx`;
    - `src/app/app/layout.tsx`, `src/app/app/page.tsx`;
    - `src/app/docs/layout.tsx`, `src/app/docs/page.mdx`, `src/app/docs/nav.ts`;
    - `src/components/*` (Wordmark, ThemeScript, ThemeToggle, SiteHeader, SiteFooter, AppBar, DocsHeader, DocsSidebar, HallmarkMark, Status, MeasurementScale, Readout, Callout, CodeBlock);
    - `src/protocol/boundary.ts`, `src/protocol/index.ts` (adapter selection; "not available" state);
    - `vitest.config.ts`, `playwright.config.ts`, `tests/unit/*.test.ts`, `tests/e2e/foundation.spec.ts`.
- **Dependencies**: none (no SDK, no chain).
- **Expected output**:
  - `pnpm --filter console dev` serves `/`, `/app` and `/docs`.
  - `/` shows the navigation, the hero with the measurement scale (example values, labeled) and the footer.
  - `/docs` shows the documentation layout with the sidebar, the introduction page and its table of contents.
  - `/app` shows the application bar and the "Protocol data is not available in this build" state.
- **Acceptance**:
  1. Typecheck and build pass with no warnings from our code.
  2. Unit tests pass.
  3. The end-to-end foundation spec passes at 1440, 768, 390 and 320 px: no horizontal overflow, no console errors, no axe violations at the WCAG 2.2 AA level, a skip link, one `h1` per page, and visible keyboard focus.
  4. Screenshots of the three routes in both themes are inspected, and the findings are recorded in STATUS.
  5. Fonts are self-hosted through `next/font`, with metric-adjusted fallbacks and no request to Google at runtime. The OFL licensing is recorded.
- **Tests**: `pnpm --filter console typecheck`, `pnpm --filter console test`, `pnpm --filter console build`, `pnpm --filter console e2e`.
- **Risks**: slow installs and builds on `/mnt/c`. Playwright needs its pinned Chromium build; if it is not cached, `pnpm exec playwright install chromium` downloads it (project-local cache, no global tool).
- **Status**: DONE (2026-12-05). Evidence in `STATUS.md`. `Readout` and `Address` moved to F5.

### F2. Local development stack

- **Objective**: one command gives a local chain with real Assay contracts, two tokens, Multicall3, and the demonstration hooks in pools, registered, bonded and active.
- **Files**: `contracts/script/DevStack.s.sol`; `docs/frontend/DEVSTACK.md` (setup, sequence, addresses, reset).
- **Contents**:
  1. Deploy the PoolManager (v4-core).
  2. Deploy MockERC20 tokens and Multicall3.
  3. Deploy the review resolver: the ENS stubs from `test/utils` in isolated mode; in fork mode, follow `Deploy.s.sol` on a Sepolia fork with a funded local account.
  4. Deploy AssayRegistry, BondVault, AssayResolver and AssayRouter; then `initialize`.
  5. Deploy `FeeOnlyHook` and `OwnedBaitHook` at CREATE2 addresses carrying their permission bits.
  6. Initialize pools and add liquidity.
  7. Register, bond and activate the hooks.
  8. Write `contracts/deployments/local.json` (gitignored).
- **Acceptance**:
  - `anvil` plus `forge script script/DevStack.s.sol --rpc-url http://127.0.0.1:8545 --broadcast --unlocked` (local only) completes.
  - A guarded swap through the honest hook executes.
  - One through the bait hook, configured above its hallmark, records a violation (checked with `cast`).
  - The manifest lists every address and the deployment block.
  - Re-running after `anvil` restarts gives the same addresses.
- **Tests**: a Foundry test that runs the stack's library functions on a local PoolManager and asserts both outcomes.
- **Risks**: CREATE2 salt mining time. Record the salts in the script.
- **Status**: DONE (2026-12-05). Isolated mode only; both hooks are `OwnedBaitHook` (see `DEVSTACK.md` section 7). Evidence in `STATUS.md`.

### F3. Public site

- **Objective**: the complete `/` and `/protocol`, `/how-it-works`, `/security` (`ROUTES.md` section 1).
- **Content**: every claim cited to `PRODUCT_BRIEF.md` section 2. The demonstration section uses the measurement scale with values labeled as examples. When F2 exists, its values may be cited as reproducible local runs, with the command shown.
- **Acceptance**:
  - Sections 1 to 9 of the brief are present.
  - The architecture diagram follows `artifact-diagramming` rules (accessible SVG, both themes).
  - No unverified link.
  - JavaScript budget: under 30 KB of compressed page-specific JavaScript beyond the shared framework baseline, reported by `report:js` (section 2).
  - End-to-end tests and axe pass at four viewports.
- **Status**: DONE (2026-12-05). Budget criterion replaced by maintainer decision; all pages within it.

### F4. Documentation

- **Objective**: the documentation structure in `ROUTES.md` section 3, with real content and search.
- **Content**: written from the plan, the decisions, `docs/OPERATORS.md`, the NatSpec and the tests. Pages about planned features say so. The SDK pages wait for M4.2 and link to `SDK_BOUNDARY.md` until then.
- **Acceptance**:
  - Every page follows the page template (purpose, why, prerequisites, steps, expected output, common errors, security considerations, limitations), where it applies.
  - Search returns headings and paragraphs from the built content.
  - Previous and next links work, and every internal link resolves (checked by a test).
  - Copy buttons work and are keyboard accessible.
  - Content is labeled by source: local DevStack data, example values, planned features, or no live data. No public addresses, metrics or deployments are invented.
- **Status**: DONE (2026-12-05). Evidence in `STATUS.md`.

### F5. Application read paths (fixture adapter first)

- **Objective**: `/app`, `/app/hooks`, `/app/hooks/[address]`, `/app/activity` and `/app/reviews` built against the boundary, developed with the fixture adapter.
- **Files**: `console/src/protocol/fixtures/*` (labeled data, D-003-consistent); `console/src/features/{overview,hooks,activity,reviews}/*`.
- **Acceptance**:
  - Every state in `ROUTES.md` section 2 is reachable and rendered: loading, empty, error, ENS unavailable, suspended, revoked, frozen bond.
  - The fixture banner is visible on every fixture-backed screen.
  - Filters use real fields only.
  - Unit tests cover the formatting and the state selection.
- **Status**: DONE (2026-12-05), against the fixture adapter. Evidence and the boundary gaps found are in `STATUS.md`.

### F6. Guarded swap workflow

- **Objective**: `/app/swap` with wallet connection (wagmi, injected connector with EIP-6963 discovery), the transaction state machine (`ARCHITECTURE.md` section 6) and the outcome panels.
- **Acceptance**:
  - Every outcome and refusal in `SDK_BOUNDARY.md` renders with the wording from `DESIGN_SYSTEM.md` section 4.
  - A predicted violation is announced before signing.
  - The form keeps its values after errors.
  - Progress is announced through a live region.
  - Wrong-network and wallet-not-connected states render.
  - Component tests cover every state.
- **Status**: DONE (2026-12-05) against the fixture adapter, with wagmi 3.7.11 and viem 2.58.3. Every acceptance item is met in fixture mode; states are covered by unit tests of the pure state machine and wording and by browser tests of the screen with a test wallet on local Anvil (no component-test library was added). The production path is blocked on M4.2: the SDK capabilities F6 needs are listed in `STATUS.md`.

### F7. SDK integration

- **Objective**: `console/src/protocol/sdk-adapter.ts` mapping the delivered M4.2 SDK to the boundary, then end-to-end runs against the F2 stack: an honest swap executes, a bait swap records a violation, and the activity screen and hook detail show both from chain logs.
- **Dependencies**: M4.2 delivered by Cursor, and F2.
- **Acceptance**:
  - No fixture banner when the `sdk` adapter is active.
  - The Playwright journey runs against Anvil with a test wallet (injected provider stub in the test only).

### F8. Validation

- **Objective**: the frontend-evidence checks on every route in both themes; keyboard and screen-reader passes on the critical journeys; performance budgets; Chromium and WebKit runs; documentation link check.
- **Acceptance**: the evidence table in STATUS, with the URL, commit, viewport, screenshot path, errors and data source for each check.

### F9. Operator screens

- **Objective**: `/app/operate`, covering:
  - the eligibility check;
  - register, bond, activate;
  - propose a hallmark, showing the tighten or loosen rule and the ETA before signing;
  - unbond, cancel and withdraw;
  - reinstate and retire;
  - settle and claim.
- **Dependencies**: SDK builders for the operator calls (`SDK_BOUNDARY.md` section 2).

## 4. Continuing the work

1. `git status`, `git log --oneline -20`.
2. Read `docs/frontend/STATUS.md` (current milestone, uncommitted state, next step).
3. `pnpm install` at the repository root (first time), then the commands of the current milestone.
4. Take the next unchecked acceptance item of the current milestone. Do not start a later milestone while the current one has failing acceptance items, unless STATUS records why.
