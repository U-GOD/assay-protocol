# Assay frontend: status

Single source of truth for frontend progress. Protocol status stays in `docs/STATUS.md`. Read this file, then `IMPLEMENTATION_PLAN.md` (milestones and acceptance), `SDK_BOUNDARY.md` (what the console may and may not do), `DESIGN_SYSTEM.md`, `ARCHITECTURE.md` and `ROUTES.md`.

## Current state

| Milestone | State | Notes |
|---|---|---|
| Stage 1 and 2 documents | Done | Approved 2026-12-05 |
| Stage 3 plan | Done | `IMPLEMENTATION_PLAN.md`, `SDK_BOUNDARY.md` |
| F1 Workspace and console foundation | DONE (Claude Code, 2026-12-05) | All five acceptance items met; see F1 evidence |
| F2 Local stack | DONE (Claude Code, 2026-12-05) | See F2 evidence |
| F3 Public site | IN PROGRESS (Claude Code, 2026-12-05) | All four routes built and tested; JavaScript budget open (see F3 evidence) |
| F4 Documentation | NOT STARTED | |
| F5 Application read paths | NOT STARTED | Fixture adapter first |
| F6 Guarded swap | NOT STARTED | |
| F7 SDK integration | BLOCKED on M4.2 (Cursor) | |
| F8 Validation | NOT STARTED | |
| F9 Operator screens | NOT STARTED | |

## Approved decisions (2026-12-05)

| ID | Decision |
|---|---|
| DS-1 | Approved: palette A light, C dark; Schibsted Grotesk, IBM Plex Sans, IBM Plex Mono. Final only after rendered screens pass inspection. Verify font licensing, loading and fallbacks. |
| FD-1 | SDK stays with Cursor (M4.2). The console builds against `SDK_BOUNDARY.md`, may use labeled development fixtures, and must not duplicate protocol logic. |
| FD-2 | Frontend directory is `console/`. No `web/`. |
| FD-3 | Approved: `contracts/script/DevStack.s.sol`, real contracts and demonstration hooks, no production behavior changes, documented setup and reset. |
| FD-4 | Approved: trader screens first, operator screens at `/app/operate` later. |
| FT-1 | Approved for inspection and use: accessibility guidance from `addyosmani/web-quality-skills` (read, not installed). Tooling discovery closed. FT-2 (Playwright MCP) not adopted. |

Standing limits from the maintainer: no extra agents, no repeated design research, no unnecessary installs, no polling, no repeated full suites, no background processes, no deployment or broadcast, no production contract changes, no pushing, one file per commit.

## F1 evidence (2026-12-05)

| Check | Command (from `console/`) | Result |
|---|---|---|
| Typecheck | `pnpm typecheck` | Pass, no output |
| Unit tests | `pnpm test` | 8 of 8 pass (`tests/unit/presentation.test.ts`) |
| Build | `pnpm build` | Pass; `/`, `/app`, `/docs` prerendered static |
| End to end | `LD_LIBRARY_PATH=$HOME/.cache/assay-chromium-libs/root/usr/lib/x86_64-linux-gnu pnpm e2e` | 24 of 24 pass: 3 routes, 4 viewports (1440, 768, 390, 320), 2 themes; no overflow, no console errors, no axe WCAG 2.2 AA violations, skip link first, one `h1` |
| Visual inspection | screenshots in `console/screens/` (ignored) | Five findings, all fixed: envelope label crossed by a marker stem (moved to an HTML legend); figure text about 7 px on phones (enlarged below 640 px); "Open the app" wrapped at 390 px (nowrap; header nav link hidden below 480 px, still in hero and footer); docs header overflow of 60 px at 320 px (section label hidden below 400 px); Markdown table not rendered by plain MDX (HTML table, no new plugin) |
| Fonts | inspection of `.next` output | Self-hosted by `next/font`; no reference to Google servers in the build; 4 latin WOFF2 files preloaded, other subsets loaded on demand by `unicode-range`; Arial fallback faces with `size-adjust` and ascent and descent overrides (no layout shift). All three families are SIL Open Font License 1.1 |

Data source for every F1 screen: static content and example values labeled as such. No chain access.

**Local browser libraries.** The cached Playwright Chromium (revision 1255, matching `@playwright/test` 1.65.1) needs `libnspr4`, `libnss3` and `libasound2`, which this WSL image lacks. They were fetched without root (`apt-get download libnspr4 libnss3 libasound2t64`) and extracted with `dpkg-deb -x` into `~/.cache/assay-chromium-libs/root`; no system change. Use the `LD_LIBRARY_PATH` prefix shown above. On a machine with these libraries, plain `pnpm e2e` works.

## F2 evidence (2026-12-05)

| Check | Command (from `contracts/`) | Result |
|---|---|---|
| Foundry test | `forge test --match-path test/integration/DevStack.t.sol` | 1 of 1 pass: both hooks Active with permission bits `0x44`; `steady` swap Executed; `bait` at 75 bp ViolationRecorded, Suspended, bond no longer counted |
| Local deployment | `anvil`, then `forge script script/DevStack.s.sol --rpc-url http://127.0.0.1:8545 --broadcast --unlocked --sender 0xf39F...2266` | Completed; manifest written to `deployments/local.json` (ignored) |
| Demonstration | same with `--sig "demo()"` | `steady` 0 (Executed), `bait` 1 (ViolationRecorded); `cast` confirms status 2 and 3, `isBonded(bait)` false, one `GuardedSwapExecuted` and one `ViolationRecorded` log |
| Reproducibility | Anvil restarted, deployment rerun | Manifest identical byte for byte (all addresses, salts, pool ids) |

Measured values (exact input 1 DEMA): baseline 996503243133298050, bound 993513733403898155 (D-003 floor, 30 bp), `steady` delivered 995506739890164752, `bait` measured 989029468809798315 (45 bp past the bound). These now drive the landing figure, labeled as a local Anvil run. Setup, addresses, reset and troubleshooting: `DEVSTACK.md`.

Deviations from the F2 plan, recorded in `DEVSTACK.md` section 7:
- Both demonstration hooks are `OwnedBaitHook`, because `FeeOnlyHook` has no `owner()` and cannot be registered by an ordinary account.
- Only the isolated mode is implemented. Fork mode needs a Sepolia RPC and is deferred.
- No Multicall3: no source in the repository, and nothing needs it yet.

## F3 evidence (2026-12-05)

| Check | Result |
|---|---|
| Routes | `/`, `/protocol`, `/how-it-works`, `/security`, all static |
| Landing sections | Hero with measured figure; the problem; seven-step flow; architecture diagram; guarantee boundaries; reproducible demonstration (table and commands); evidence and status; call to action |
| Typecheck, unit tests, build | Pass; 12 of 12 unit tests (adds truncating formatter tests) |
| End to end | 50 of 50 pass: 6 routes x 4 viewports x 2 themes (overflow, console errors, axe WCAG 2.2 AA, skip link, one `h1`), plus site-menu keyboard test and docs-menu default-state test |
| Visual inspection | Desktop and 390 px for all site pages; element captures at 390 and 320 px of the figure, menu and tables. Fixed: the close figure labels at 390 px (bound label now ends at its line); the docs menu now starts closed below 960 px and open on desktop; base-unit numbers wrapping mid-group (now wrap only at commas, and the demo table stacks below 640 px) |
| Accuracy review | Fixed: the hero called the bait amount "delivered" (a violating swap delivers nothing); the namer rule includes accounts the hook approves; bound rounding favors the hook, not the trader; the bounty default is the swap's sender, not necessarily the trader. Custom-curve hooks are stated as unsupported everywhere |
| JavaScript budget | **Not met.** Every page loads about 174 KB of compressed JavaScript, of which about 165 KB is the shared Next.js 16.4.6 and React 19.3.1 runtime, and 4 to 9 KB is our code. The 90 KB budget cannot be met with the approved App Router stack. Proposed replacement criterion: page-specific JavaScript under 30 KB compressed beyond the framework baseline, with the baseline recorded per release. Needs the maintainer's acknowledgment |

## Known issues and open points

- F3: the JavaScript budget above.
- The stacked demo table below 640 px uses `display: block` on table rows. Chromium keeps table semantics; WebKit may not. Verify in F8 (WebKit run) and add explicit roles if needed.
- The architecture diagram scrolls horizontally below 700 px inside a focusable region, rather than shrinking text below a legible size.
- Without JavaScript, the collapsed menus stay closed below 960 px. Every destination is also linked from the footer.

- `Readout` and `Address` primitives are deferred to F5, where they first have data to show; F1 built the others.

- The prototype renders found four fixes, applied in the tokens: faint grey is not used for text; control borders get a token; dark code blocks get a border; the network indicator is neutral.
- `eth_simulateV1` availability is to be checked in F6 and F7 (`ARCHITECTURE.md` section 9).
- The hero numbers are measured DevStack values, labeled as a local Anvil run. No invented example values remain on the site.

## Handoff

### 2026-12-05, Claude Code (F2 done, F3 in progress)

- **Completed**:
  - F2: `contracts/script/DevStack.s.sol`, `contracts/test/integration/DevStack.t.sol`, `docs/frontend/DEVSTACK.md`; `.gitignore` covers `deployments/local.json`.
  - F3: four site routes, `ArchitectureDiagram`, `Collapsible`, `SiteNavLinks`, `Digits`, the truncating formatter, measured demo data, and the extended e2e spec.
- **Open in F3**: the JavaScript budget decision (above).
- **Next**: F4, documentation content and search (`IMPLEMENTATION_PLAN.md`). F4 can include a DevStack page in the docs, so the landing page can link to it instead of naming the repository path.
- **Resume**: `git log --oneline -60`; read this file; from `console/`: `pnpm build`, then the e2e command in the F1 evidence. For a local chain, see `DEVSTACK.md`.

### 2026-12-05, Claude Code (approval, plan, F1)

- **Completed**: `IMPLEMENTATION_PLAN.md`, `SDK_BOUNDARY.md`; Stage 2 documents revised for `console/` and the boundary; F1 complete (evidence above), committed one file per commit, not pushed.
- **Next**: F2, `contracts/script/DevStack.s.sol` and `docs/frontend/DEVSTACK.md`, as specified in `IMPLEMENTATION_PLAN.md`. F3 (public site) can proceed in parallel on example values.
- **Resume**: `git log --oneline -40`; read this file; `pnpm install` at the root; `pnpm --filter console dev` (port 3100).
